package mx.x04g.remote;

import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.Base64;
import java.util.Iterator;
import java.util.zip.CRC32;
import javax.crypto.Cipher;
import javax.crypto.spec.SecretKeySpec;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Tuya 3.3 over a single, explicitly selected LAN. No DNS, WAN or automatic replay. */
final class L20 {
    interface Local {
        boolean accepts(InetAddress a);
        Socket tcp() throws Exception;
        void bind(DatagramSocket s) throws Exception;
    }

    private static final int CONTROL = 7, STATUS = 8, QUERY = 10;
    static final String UNCERTAIN =
        "Resultado incierto. Comprueba el equipo antes de repetir.";
    private static final String REJECTED = "El L20 rechazó la orden.";
    final Local net;
    final String id;
    final byte[] key;
    int seq = (int) System.nanoTime() & 0x3fffffff;
    volatile boolean cancel;

    L20(Local net, String id, String secret) {
        this.net = net;
        this.id = id;
        this.key = secret.getBytes(UTF_8);
        if (!id.matches("[a-zA-Z0-9_-]{1,128}") || key.length != 16)
            throw new IllegalArgumentException("Perfil incorrecto");
    }

    static byte[] crypt(byte[] bytes, byte[] key, int mode) throws Exception {
        Cipher c = Cipher.getInstance("AES/ECB/PKCS5Padding");
        c.init(mode, new SecretKeySpec(key, "AES"));
        return c.doFinal(bytes);
    }

    static int crc(byte[] b, int len) {
        CRC32 c = new CRC32();
        c.update(b, 0, len);
        return (int) c.getValue();
    }

    // Keep the Windows serializer's field order, including inside the DP201 string.
    // Android JSONObject.quote escapes forward slashes even inside Base64 data.
    private static final String[] ORDER = {
        "gwId", "devId", "uid", "t", "dps", "201", "control", "rf_type", "study_feq",
        "feq", "mode", "rate", "ver", "type", "head", "key1", "code", "times", "delay", "intervals"
    };

    private static String compact(JSONObject o) throws Exception {
        StringBuilder s = new StringBuilder("{");
        int count = 0;
        for (String name : ORDER) {
            if (!o.has(name)) continue;
            if (count++ != 0) s.append(',');
            s.append('"').append(name).append("\":");
            Object value = o.get(name);
            if (value instanceof JSONObject) s.append(compact((JSONObject) value));
            else if (value instanceof Integer) s.append(value);
            else if (value instanceof String)
                s.append(JSONObject.quote((String) value).replace("\\/", "/"));
            else throw new IOException("Tipo de dato no admitido por el L20.");
        }
        if (count != o.length()) throw new IOException("Campo no admitido por el L20.");
        return s.append('}').toString();
    }

    byte[] frame(JSONObject op) throws Exception {
        return frame(op, System.currentTimeMillis() / 1000);
    }

    byte[] frame(JSONObject op, long seconds) throws Exception {
        JSONObject p = new JSONObject().put("devId", id).put("uid", id)
            .put("t", String.valueOf(seconds));
        if (op == null) p.put("gwId", id);
        else p.put("dps", new JSONObject().put("201", compact(op)));
        byte[] body = crypt(compact(p).getBytes(UTF_8), key, Cipher.ENCRYPT_MODE);
        int size = body.length + (op == null ? 0 : 15) + 8;
        if (size > 65520) throw new IOException("Señal demasiado larga");
        ByteBuffer b = ByteBuffer.allocate(16 + size);
        b.putInt(0x55aa).putInt(++seq).putInt(op == null ? QUERY : CONTROL).putInt(size);
        if (op != null) b.put("3.3".getBytes(UTF_8)).put(new byte[12]);
        b.put(body);
        b.putInt(crc(b.array(), b.position())).putInt(0xaa55);
        return b.array();
    }

    private static void checkFrame(byte[] b) throws IOException {
        ByteBuffer p = ByteBuffer.wrap(b);
        int n = b.length;
        if (n < 28 || n > 65536 || p.getInt(0) != 0x55aa || p.getInt(12) != n - 16
            || p.getInt(n - 4) != 0xaa55 || crc(b, n - 8) != p.getInt(n - 8))
            throw new IOException("Trama incorrecta del L20.");
    }

    static byte[] unpack(byte[] b) throws IOException {
        checkFrame(b);
        if (ByteBuffer.wrap(b).getInt(16) != 0) throw new IOException(REJECTED);
        return Arrays.copyOfRange(b, 20, b.length - 8);
    }

    static long now() { return System.nanoTime() / 1000000; }

    private void checkCancel() throws IOException {
        if (cancel) throw new IOException("Operación cancelada.");
    }

    // Keep partial frames across short idle reads. The absolute deadline never resets.
    private void fill(Socket s, byte[] b, int start, int end, long deadline) throws Exception {
        for (int i = start; i < end;) {
            checkCancel();
            long left = deadline - now();
            if (left <= 0) {
                if (i == 0) throw new IdleReadTimeout();
                throw new SocketTimeoutException("Se agotó el tiempo de espera.");
            }
            s.setSoTimeout((int) Math.min(left, 250));
            try {
                int n = s.getInputStream().read(b, i, end - i);
                if (n < 0) throw new EOFException("El L20 cerró la conexión.");
                i += n;
            } catch (SocketTimeoutException tick) {
                // Recheck cancellation and deadline, preserving all bytes received.
            }
        }
    }

    private ByteBuffer receive(Socket s, long deadline) throws Exception {
        byte[] h = new byte[16];
        fill(s, h, 0, 16, deadline);
        ByteBuffer header = ByteBuffer.wrap(h);
        int len = header.getInt(12);
        if (header.getInt(0) != 0x55aa || len < 12 || len > 65520)
            throw new IOException("Cabecera incorrecta del L20.");
        byte[] b = Arrays.copyOf(h, len + 16);
        fill(s, b, 16, b.length, deadline);
        checkFrame(b);
        return ByteBuffer.wrap(b);
    }

    private String decode(ByteBuffer frame) throws Exception {
        if (frame.getInt(16) != 0) throw new IOException(REJECTED);
        return decryptPayload(frame);
    }

    private String decryptPayload(ByteBuffer frame) throws Exception {
        int n = frame.capacity() - 28;
        if (n == 0) return "";
        byte[] data = frame.array();
        int off = 20;
        if (n % 16 == 15 && data[20] == '3' && data[21] == '.' && data[22] == '3') off += 15;
        byte[] plain = crypt(Arrays.copyOfRange(data, off, data.length - 8), key, Cipher.DECRYPT_MODE);
        return UTF_8.newDecoder().decode(ByteBuffer.wrap(plain)).toString().trim();
    }

    String read(Socket s, long deadline, boolean query) throws Exception {
        return readFrame(receive(s, deadline),query);
    }

    private String readFrame(ByteBuffer f, boolean query) throws Exception {
        int cmd = f.getInt(8);
        if (query && cmd != STATUS && (cmd != QUERY || f.getInt(4) != seq)) return "";
        if (!query && cmd != CONTROL && cmd != STATUS && cmd != QUERY && cmd != 16) return "";
        // Some L20 firmware replies to a read-only query after reboot with return
        // code 1 and a known encrypted DP_QUERY rejection. Require a matching
        // sequence, valid framing, local-key decryption and that exact rejection.
        // The command and learning paths always retain strict return-code checks.
        if (query && cmd == QUERY && f.getInt(4) == seq && f.getInt(16) == 1) {
            String text = decryptPayload(f);
            if (rejection(text)) return text;
            throw new IOException(REJECTED);
        }
        return decode(f);
    }

    Socket open(InetAddress a) throws Exception {
        return open(a, now() + 1500);
    }

    private Socket open(InetAddress a, long deadline) throws Exception {
        checkCancel();
        if (!(a instanceof Inet4Address) || !a.isSiteLocalAddress() || !net.accepts(a))
            throw new IOException("Fuera de la LAN");
        if (now() >= deadline) throw new SocketTimeoutException();
        Socket s = net.tcp();
        try {
            s.setTcpNoDelay(true);
            long left = deadline - now();
            if (left <= 0) throw new SocketTimeoutException();
            s.connect(new InetSocketAddress(a, 6668), (int) Math.min(left, 1500));
            return s;
        } catch (Exception e) {
            s.close();
            throw new IOException("No se abrió la conexión local TCP 6668. No se envió la orden.", e);
        }
    }

    static JSONObject dps(JSONObject o) {
        for (int i = 0; i < 5 && o != null; i++, o = o.optJSONObject("data")) {
            JSONObject fields = o.optJSONObject("dps");
            if (fields != null) return fields;
        }
        return null;
    }

    private static boolean rejection(String s) {
        return s.equals("json obj data unvalid") || s.equals("data unvalid")
            || s.equals("json data unvalid");
    }

    private static boolean rejection(JSONObject o) {
        return o.has("error") || o.has("Err") || o.has("err") || Boolean.FALSE.equals(o.opt("success"));
    }

    boolean verify(InetAddress a) {
        return verify(a, now() + 4000);
    }

    private boolean verify(InetAddress a, long deadline) {
        long end = Math.min(deadline, now() + 4000);
        try (Socket s = open(a, end)) {
            s.getOutputStream().write(frame(null));
            while (now() < end) {
                String r = read(s, end, true);
                if (r.isEmpty()) continue;
                // This firmware may reject DP_QUERY even when the local key is correct.
                return statusValid(r);
            }
        } catch (Exception ignored) { }
        return false;
    }

    private boolean statusValid(String r) throws Exception {
        if (r.isEmpty()) return false;
        if (rejection(r)) return true;
        JSONObject o = new JSONObject(r);
        return id.equals(o.optString("devId", id)) && id.equals(o.optString("gwId", id))
            && (dps(o) != null || rejection(o) || Boolean.TRUE.equals(o.opt("success")));
    }

    // A remote health check must match the exact request, including its sequence.
    boolean verifiedReply(byte[] bytes) throws Exception {
        checkFrame(bytes);
        ByteBuffer f = ByteBuffer.wrap(bytes);
        return f.getInt(8)==QUERY && f.getInt(4)==seq && statusValid(readFrame(f,true));
    }

    boolean matchesAnnouncement(InetAddress a, byte[] wire, byte[] udpKey) throws Exception {
        if (!(a instanceof Inet4Address) || !a.isSiteLocalAddress() || !net.accepts(a)) return false;
        byte[] bytes = crypt(unpack(wire), udpKey, Cipher.DECRYPT_MODE);
        JSONObject o = new JSONObject(new String(bytes, UTF_8));
        return id.equals(o.optString("gwId")) && a.getHostAddress().equals(o.optString("ip"));
    }

    InetAddress locate(String last, boolean force) throws Exception {
        return locate(last, force, force ? 17000 : 21000);
    }

    // A widget has a shorter lifecycle. The same absolute deadline covers TCP
    // validation of the cached IP, UDP discovery and TCP validation of a new IP.
    InetAddress locate(String last, boolean force, int maxMillis) throws Exception {
        checkCancel();
        if (maxMillis <= 0) throw new SocketTimeoutException("No queda tiempo para buscar el L20.");
        long deadline = now() + maxMillis;
        if (!force && last != null && last.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}")) {
            String[] parts = last.split("\\.");
            byte[] bytes = new byte[4];
            for (int i = 0; i < 4; i++) bytes[i] = (byte) Integer.parseInt(parts[i]);
            InetAddress a = InetAddress.getByAddress(bytes);
            if (a.getHostAddress().equals(last) && verify(a, deadline)) return a;
        }
        checkCancel();
        if (now() >= deadline) throw new SocketTimeoutException("El L20 no respondió a tiempo.");
        boolean announced = false;
        byte[] k = MessageDigest.getInstance("MD5").digest("yGAdlopoPVldABfn".getBytes(UTF_8));
        try (DatagramSocket s = new DatagramSocket(null)) {
            s.setReuseAddress(true);
            s.bind(new InetSocketAddress(6667));
            net.bind(s);
            long end = Math.min(deadline, now() + 17000);
            while (!cancel && now() < end) {
                s.setSoTimeout((int) Math.max(1, Math.min(400, end - now())));
                DatagramPacket packet = new DatagramPacket(new byte[8192], 8192);
                try { s.receive(packet); } catch (SocketTimeoutException tick) { continue; }
                InetAddress a = packet.getAddress();
                try {
                    if (!matchesAnnouncement(a, Arrays.copyOf(packet.getData(), packet.getLength()), k)) continue;
                    announced = true;
                    if (verify(a, deadline)) return a;
                } catch (Exception ignored) { /* Ignore unrelated LAN traffic. */ }
            }
        } catch (SocketException error) {
            throw new IOException("No se pudo escuchar UDP 6667 en la red local. Revisa WiFi y permisos.", error);
        }
        checkCancel();
        if (announced) throw new IOException("L20 detectado, sin verificación. Revisa la clave local y TCP 6668.");
        throw new IOException("L20 sin verificar. Revisa la red local, el perfil y UDP 6667.");
    }

    static JSONObject study(boolean rf, boolean exit, String freq) throws Exception {
        if (!rf) return new JSONObject().put("control", exit ? "study_exit" : "study");
        if (!"0".equals(freq) && !"433.92".equals(freq)) throw new IOException("Frecuencia no compatible.");
        return new JSONObject().put("control", exit ? "rfstudy_exit" : "rf_study")
            .put("rf_type", "sub_2g").put("study_feq", freq).put("ver", "2");
    }

    // DP202 is shared between IR and RF. Reject a stale payload of the other kind.
    static String candidate(boolean rf, Object value) {
        if (!(value instanceof String)) return null;
        String code = ((String) value).trim();
        if (code.isEmpty() || code.length() > 32768) return null;
        if (!rf && code.length() % 4 == 1 && code.startsWith("1")) code = code.substring(1);
        try {
            byte[] raw = Base64.getDecoder().decode(code);
            if (rf) {
                String json = UTF_8.newDecoder().decode(ByteBuffer.wrap(raw)).toString().trim();
                if (!json.startsWith("{") || !json.endsWith("}")) return null;
                JSONObject d = new JSONObject(json);
                if (!"2".equals(d.optString("ver")) || !Integer.valueOf(1).equals(d.opt("num"))
                    || !(d.opt("data0") instanceof String)
                    || Base64.getDecoder().decode(d.getString("data0")).length == 0
                    || d.optJSONArray("lv") == null || d.optJSONArray("lv").length() != 1) return null;
                Object level = d.optJSONArray("lv").opt(0);
                if (!Integer.valueOf(0).equals(level) && !Integer.valueOf(1).equals(level)) return null;
                for (Iterator<String> it = d.keys(); it.hasNext();) {
                    String k = it.next();
                    if (k.matches("data[0-9]+") && !k.equals("data0")) return null;
                }
                for (String name : new String[]{"study_feq", "feq"}) {
                    if (!d.has(name)) continue;
                    double f = Double.parseDouble(d.optString(name));
                    if (!Double.isFinite(f) || f != 0 && (f < 250 || f > 1000)) return null;
                }
            } else {
                if (raw.length < 12 || raw.length > 8192 || raw.length % 2 != 0) return null;
                int sum = 0;
                for (int i = 0; i < raw.length; i += 2) {
                    int us = (raw[i] & 255) | ((raw[i + 1] & 255) << 8);
                    sum += us;
                    if (us < 20 || sum > 2000000) return null;
                }
                String asText = new String(raw, UTF_8).trim();
                if (asText.startsWith("{") && asText.endsWith("}")) return null;
            }
            return code;
        } catch (Exception malformed) { return null; }
    }

    static JSONObject transmit(boolean rf, String code, int times) throws Exception {
        code = candidate(rf, code);
        if (code == null || times < 1 || times > 6) throw new IOException("Señal no compatible.");
        if (!rf) return new JSONObject().put("control", "send_ir")
            .put("type", 0).put("head", "").put("key1", "1" + code);
        // Retain the Windows controller's RF v2 schema for this particular L20.
        return new JSONObject().put("control", "rfstudy_send").put("rf_type", "sub_2g")
            .put("feq", 0).put("mode", 0).put("rate", 0).put("ver", "2")
            .put("key1", new JSONObject().put("code", code).put("times", times)
                .put("delay", 0).put("intervals", 0));
    }

    private String acknowledgement(ByteBuffer f) throws Exception {
        if (f.getInt(16) != 0) return REJECTED;
        String text = decode(f);
        if (rejection(text)) return REJECTED;
        if (!text.isEmpty()) {
            JSONObject o = new JSONObject(text);
            if (rejection(o)) return REJECTED;
            if (!Boolean.TRUE.equals(o.opt("success")) && dps(o) == null) return UNCERTAIN;
        }
        return "El L20 recibió la orden. Comprueba el resultado físico.";
    }

    String controlReply(byte[] bytes) throws Exception {
        checkFrame(bytes);
        ByteBuffer f=ByteBuffer.wrap(bytes);
        if (f.getInt(8)!=CONTROL || f.getInt(4)!=seq) return UNCERTAIN;
        return acknowledgement(f);
    }

    private String sendOnce(Socket s, byte[] packet) {
        try {
            s.getOutputStream().write(packet);
            long end = now() + 3200;
            for (int i = 0; i < 8; i++) {
                ByteBuffer f = receive(s, end);
                // An unrelated status update must never count as an acknowledgement.
                if (f.getInt(8) != CONTROL || f.getInt(4) != seq) continue;
                return acknowledgement(f);
            }
        } catch (Exception uncertain) { /* Never retry a write with an unknown result. */ }
        return UNCERTAIN;
    }

    // Keep the standard timeout behavior for learning. A diagnostic distinguishes an
    // idle window from a partial TCP frame, which cannot count as a quiet window.
    private static final class IdleReadTimeout extends SocketTimeoutException {
        IdleReadTimeout() { super("Se agotó el tiempo de espera."); }
    }

    // Only the metadata reported by the L20 is classified. No frequency is measured.
    private static String observationKind(String code) throws Exception {
        JSONObject data = new JSONObject(new String(Base64.getDecoder().decode(code), UTF_8));
        boolean explicit = false;
        for (String field : new String[]{"study_feq", "feq"}) {
            if (!data.has(field)) continue;
            double mhz = Double.parseDouble(data.optString(field));
            if (mhz == 0) continue;
            if (Math.round(mhz * 100) != 43392) return "other";
            explicit = true;
        }
        return explicit ? "capture" : "unspecified";
    }

    // Receive-only diagnostic. Never accept an emission payload or return a captured key.
    String observe433(InetAddress ip, int durationMs, Runnable ready) throws Exception {
        if (durationMs <= 0 || durationMs > 30000)
            throw new IOException("Duración de escucha no válida.");
        byte[] start = frame(study(true, false, "433.92"));
        int request = seq;
        try (Socket s = open(ip)) {
            checkCancel();
            try {
                s.getOutputStream().write(start);
                ready.run();
                long end = now() + durationMs;
                boolean confirmed = false;
                while (now() < end) {
                    ByteBuffer f;
                    try {
                        f = receive(s, end);
                    } catch (IdleReadTimeout idle) {
                        break;
                    } catch (SocketTimeoutException partial) {
                        throw new IOException("Respuesta incompleta del L20 durante la escucha.");
                    }
                    checkCancel();
                    int cmd = f.getInt(8);
                    boolean ack = cmd == CONTROL && f.getInt(4) == request;
                    if (!ack && cmd != STATUS && cmd != 16) continue;
                    String text = decode(f);
                    if (rejection(text)) throw new IOException(REJECTED);
                    if (text.isEmpty()) {
                        if (ack) confirmed = true;
                        continue;
                    }
                    JSONObject response = new JSONObject(text);
                    if (rejection(response)) throw new IOException(REJECTED);
                    JSONObject fields = dps(response);
                    if (ack && (Boolean.TRUE.equals(response.opt("success")) || fields != null))
                        confirmed = true;
                    if (fields == null) continue;
                    for (String dp : new String[]{"202", "2"}) {
                        String code = candidate(true, fields.opt(dp));
                        if (code != null) return observationKind(code);
                    }
                }
                checkCancel();
                return confirmed ? "none" : "unconfirmed";
            } finally {
                s.getOutputStream().write(frame(study(true, true, "433.92")));
            }
        } catch (SocketException failure) {
            throw new IOException("Falló la conexión local con el L20 durante la escucha.");
        } catch (org.json.JSONException | java.security.GeneralSecurityException failure) {
            throw new IOException("El L20 devolvió una respuesta no válida durante la escucha.");
        }
    }

    String run(InetAddress ip, boolean rf, String freq, String code, int times, Runnable ready)
        throws Exception {
        byte[] packet = frame(code != null ? transmit(rf, code, times) : study(rf, false, freq));
        try (Socket s = open(ip)) {
            checkCancel();
            if (code != null) return sendOnce(s, packet);
            try {
                s.getOutputStream().write(packet);
                ready.run();
                long end = now() + 30000;
                while (now() < end) {
                    String r = read(s, end, false);
                    checkCancel();
                    if (r.isEmpty()) continue;
                    if (rejection(r)) throw new IOException(REJECTED);
                    JSONObject o = new JSONObject(r);
                    if (rejection(o)) throw new IOException(REJECTED);
                    JSONObject fields = dps(o);
                    if (fields == null) continue;
                    for (String dp : new String[]{"202", "2"}) {
                        String c = candidate(rf, fields.opt(dp));
                        if (c != null) return c;
                    }
                }
            } catch (SocketTimeoutException timeout) {
                // Report a user-facing timeout after closing the learning session.
            } finally {
                s.getOutputStream().write(frame(study(rf, true, freq)));
            }
            throw new IOException("Sin señal. Acerca el mando e inténtalo de nuevo.");
        }
    }
}

