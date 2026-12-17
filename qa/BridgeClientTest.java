package mx.x04g.remote;

import java.io.IOException;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.security.SecureRandom;
import java.util.*;
import java.util.zip.CRC32;
import javax.crypto.AEADBadTagException;
import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import org.json.JSONObject;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Independent in-memory peer for puente/server.py. No HTTP client or socket is used. */
public final class BridgeClientTest {
    private static final String ID = "test-fixture", SECRET = "0123456789ABCDEF";
    private static final String HOST = "home.bridge.test", SECOND = "relay-b.example";
    private static final String IP = "192.168.0.42";
    private static final String RF = b64(("{\"ver\":\"2\",\"num\":1,\"lv\":[0],"
            + "\"data0\":\"AQIDBA==\",\"study_feq\":\"433.92\"}").getBytes(UTF_8));
    private static final String IR = b64(new byte[]{50,0,50,0,50,0,50,0,50,0,50,0});
    private static final SecureRandom random = new SecureRandom();
    private static int checks;

    private static void check(boolean ok, String why) {
        if (!ok) throw new AssertionError(why);
        checks++;
    }

    private static String b64(byte[] data) { return Base64.getEncoder().encodeToString(data); }

    private static byte[] gcm(int mode, String direction, String host, byte[] iv, byte[] data, byte[] binding)
            throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(SECRET.getBytes(UTF_8), "HmacSHA256"));
        byte[] key = mac.doFinal(("X04G-L20-2|" + direction + "|" + ID).getBytes(UTF_8));
        Cipher aes = Cipher.getInstance("AES/GCM/NoPadding");
        aes.init(mode, new SecretKeySpec(key, "AES"), new GCMParameterSpec(128, iv));
        String aad = binding == null ? "X04G-REQ-2|" + host : "X04G-RES-2|" + host + "|";
        aes.updateAAD(aad.getBytes(UTF_8));
        if (binding != null) aes.updateAAD(binding);
        return aes.doFinal(data);
    }

    private static byte[] inner(int mode, byte[] data) throws Exception {
        Cipher aes = Cipher.getInstance("AES/ECB/PKCS5Padding");
        aes.init(mode, new SecretKeySpec(SECRET.getBytes(UTF_8), "AES"));
        return aes.doFinal(data);
    }

    private static int checksum(byte[] data) {
        CRC32 crc = new CRC32();
        crc.update(data, 0, data.length - 8);
        return (int) crc.getValue();
    }

    private static byte[] packet(int seq, int cmd, int ret, String text) throws Exception {
        byte[] payload = text.isEmpty() ? new byte[0] : inner(Cipher.ENCRYPT_MODE, text.getBytes(UTF_8));
        ByteBuffer out = ByteBuffer.allocate(28 + payload.length);
        out.putInt(0x55aa).putInt(seq).putInt(cmd).putInt(12 + payload.length).putInt(ret);
        out.put(payload).putInt(checksum(out.array())).putInt(0xaa55);
        return out.array();
    }

    private static final class Peer implements BridgeClient.Post {
        final String host, origin;
        final List<Integer> operations = new ArrayList<>();
        final Set<String> nonces = new HashSet<>();
        String fault = "";
        byte[] previous;
        Integer next;
        int calls;
        boolean ir;

        Peer() { this(HOST, "https://" + HOST); }
        Peer(String host, String origin) { this.host = host; this.origin = origin; }

        BridgeClient client() throws Exception {
            return new BridgeClient(ID, SECRET, RemoteEndpoint.parse(origin), this);
        }

        private void inspect(byte[] frame, int cmd, int seq) throws Exception {
            ByteBuffer in = ByteBuffer.wrap(frame);
            check(frame.length >= 28 && frame.length <= 65536 && in.getInt(0) == 0x55aa
                    && in.getInt(12) == frame.length - 16 && in.getInt(frame.length - 8) == checksum(frame)
                    && in.getInt(frame.length - 4) == 0xaa55, "inner envelope");
            check(cmd == 10 || cmd == 7, "unexpected operation");
            if (cmd == 7) {
                check(next != null && seq == next, "one control, immediately after this query");
                next = null;
                check(Arrays.equals(Arrays.copyOfRange(frame, 16, 31),
                        Arrays.copyOf("3.3".getBytes(UTF_8), 15)), "control header");
            } else {
                next = seq + 1;
            }
            byte[] data = inner(Cipher.DECRYPT_MODE, Arrays.copyOfRange(frame, cmd == 10 ? 16 : 31, frame.length - 8));
            JSONObject json = new JSONObject(new String(data, UTF_8));
            check(ID.equals(json.getString("devId")) && ID.equals(json.getString("uid")), "inner ID");
            if (cmd == 10) {
                check(ID.equals(json.getString("gwId")) && !json.has("dps"), "read-only query");
            } else {
                JSONObject op = new JSONObject(json.getJSONObject("dps").getString("201"));
                check(op.getString("control").equals(ir ? "send_ir" : "rfstudy_send"), "control kind");
                check(ir ? op.getString("key1").equals("1" + IR) :
                        op.getJSONObject("key1").getString("code").equals(RF), "signal preserved");
                if (!ir) check(op.getJSONObject("key1").getInt("times") == 4, "four repeats inside one command");
            }
        }

        public byte[] exchange(byte[] body) throws Exception {
            try { return respond(body); }
            catch (SocketTimeoutException expected) { throw expected; }
            catch (Exception e) { throw new AssertionError("peer failed to validate the request", e); }
        }

        private byte[] respond(byte[] body) throws Exception {
            calls++;
            check(body.length > 32 && body.length <= 90000, "request size");
            check(Arrays.equals(Arrays.copyOf(body, 4), "X4G2".getBytes(UTF_8)), "protocol 2 prefix");
            byte[] nonce = Arrays.copyOfRange(body, 4, 16);
            check(nonces.add(b64(nonce)), "request nonce reused");
            byte[] encryptedRequest = Arrays.copyOfRange(body, 16, body.length);
            byte[] clear = gcm(Cipher.DECRYPT_MODE, "request", host, nonce, encryptedRequest, null);
            String otherHost = HOST.equals(host) ? SECOND : HOST;
            try {
                gcm(Cipher.DECRYPT_MODE, "request", otherHost, nonce, encryptedRequest, null);
                throw new AssertionError("request also valid for a different host");
            } catch (AEADBadTagException expected) {
                checks++;
            }
            JSONObject record = new JSONObject(new String(clear, UTF_8));
            check(record.length() == 2 && record.get("frame") instanceof String
                    && (record.get("time") instanceof Integer || record.get("time") instanceof Long)
                    && Math.abs(record.getLong("time") - System.currentTimeMillis() / 1000) <= 90, "request schema");
            byte[] wire = Base64.getDecoder().decode(record.getString("frame"));
            int seq = ByteBuffer.wrap(wire).getInt(4), cmd = ByteBuffer.wrap(wire).getInt(8);
            operations.add(cmd);
            inspect(wire, cmd, seq);
            if ("drop".equals(fault)) throw new SocketTimeoutException("Synthetic lost reply");
            if ("replay".equals(fault)) {
                check(previous != null, "missing recorded reply");
                return previous.clone();
            }
            if ("truncated".equals(fault)) return new byte[19];
            JSONObject result = new JSONObject();
            if (fault.startsWith("error-")) {
                result.put("error", fault.substring(6));
            } else {
                String payload = cmd == 10 ? new JSONObject().put("devId", ID).put("dps", new JSONObject()).toString() : "";
                if ("other-id".equals(fault)) payload = "{\"devId\":\"other\",\"dps\":{}}";
                if ("success".equals(fault)) payload = "{\"success\":true}";
                if ("restart".equals(fault)) payload = "json obj data unvalid";
                int ret = "restart".equals(fault) || "reject".equals(fault) ? 1 : 0;
                byte[] frame = packet("seq".equals(fault) ? seq - 1 : seq, "kind".equals(fault) ? 8 : cmd, ret, payload);
                if ("bad-crc".equals(fault)) frame[frame.length - 8] ^= 1;
                String address = switch (fault) {
                    case "public" -> "192.0.2.8";
                    case "changed-ip" -> "192.168.0.43";
                    default -> IP;
                };
                result.put("ip", address).put("frame", b64(frame));
            }
            byte[] iv = new byte[12];
            random.nextBytes(iv);
            if ("binding".equals(fault)) nonce[0] ^= 1;
            byte[] encrypted = gcm(Cipher.ENCRYPT_MODE, "wrong-key".equals(fault) ? "request" : "response",
                    "other-host".equals(fault) ? otherHost : host, iv, result.toString().getBytes(UTF_8), nonce);
            if ("tag".equals(fault)) encrypted[encrypted.length - 1] ^= 1;
            previous = ByteBuffer.allocate(iv.length + encrypted.length).put(iv).put(encrypted).array();
            return previous.clone();
        }
    }

    private static void rejectedProbe(Peer peer, BridgeClient client, String fault) throws Exception {
        peer.fault = fault;
        int before = peer.calls;
        try {
            L20Route route = client.probe();
            check(route == null, "unverified probe accepted: " + fault);
        } catch (IOException expected) {
            check(expected.getMessage() != null && !expected.getMessage().contains(SECRET), "safe error: " + fault);
        }
        check(peer.calls == before + 1 && peer.operations.size() == peer.calls
                && peer.operations.get(before) == 10, "one query only: " + fault);
    }

    private static void invalidRoute(BridgeClient client, Peer peer, L20Route route) throws Exception {
        int before = peer.calls;
        try {
            client.send(route, true, RF, 4);
            throw new AssertionError("route accepted without a fresh verification");
        } catch (IOException expected) {
            check(peer.calls == before, "invalid route reached the relay");
        }
    }

    private static void send(String fault, boolean ir) throws Exception {
        send(new Peer(), fault, ir);
    }

    private static void send(Peer peer, String fault, boolean ir) throws Exception {
        peer.ir = ir;
        BridgeClient client = peer.client();
        L20Route route = client.probe();
        check(route.remote && IP.equals(route.address.getHostAddress()), "remote IP from verified query");
        check(peer.operations.equals(List.of(10)), "probe can only query");
        peer.fault = fault;
        String reply = client.send(route, !ir, ir ? IR : RF, ir ? 1 : 4);
        if (fault.isEmpty() || "success".equals(fault)) check(reply.contains("recibió"), "valid ACK: " + reply);
        else if ("reject".equals(fault)) check(reply.contains("rechazó"), "explicit rejection");
        else check(L20.UNCERTAIN.equals(reply), "unknown outcome: " + fault);
        check(peer.calls == 2 && peer.operations.equals(List.of(10, 7)), "no automatic retry: " + fault);
        invalidRoute(client, peer, route);
    }

    private static void endpointBinding() throws Exception {
        String input = "https://Relay-B.Example:8443/";
        RemoteEndpoint endpoint = RemoteEndpoint.parse(input);
        check(SECOND.equals(endpoint.host), "lowercase hostname without port");
        check(("https://" + SECOND + ":8443").equals(endpoint.origin), "HTTPS origin retains port");
        check((endpoint.origin + "/v1/l20").equals(endpoint.url().toString()), "fixed bridge path");
        // Verify both hosts in one process. A different hostname must fail
        // even when the local key, request nonce and device sequence match.
        send(new Peer(SECOND, input), "", true);
        send(new Peer(SECOND, input), "other-host", false);
        Peer first = new Peer(), second = new Peer(SECOND, input);
        BridgeClient origin = first.client(), alternate = second.client();
        L20Route ticket = origin.probe();
        invalidRoute(alternate, second, ticket);
        rejectedProbe(second, alternate, "other-host");
        check(first.operations.equals(List.of(10)), "other origin cannot consume original ticket");
    }

    public static void main(String[] args) throws Exception {
        endpointBinding();
        for (String fault : List.of("binding", "tag", "wrong-key", "truncated", "drop", "seq",
                "kind", "bad-crc", "public", "other-id", "other-host", "error-busy", "error-offline",
                "error-clock", "error-duplicate", "error-uncertain")) {
            Peer peer = new Peer();
            rejectedProbe(peer, peer.client(), fault);
        }
        Peer prior = new Peer();
        check(prior.client().probe().remote, "first probe");
        rejectedProbe(prior, prior.client(), "replay");
        Peer restart = new Peer();
        restart.fault = "restart";
        check(restart.client().probe().remote, "verified encrypted cold-start rejection");
        Peer one = new Peer(), other = new Peer();
        BridgeClient client = one.client();
        L20Route route = client.probe();
        invalidRoute(other.client(), other, route);
        invalidRoute(client, one, new L20Route(route.device, route.address, true));
        L20Route refreshed = client.probe();
        invalidRoute(client, one, route);
        rejectedProbe(one, client, "binding");
        invalidRoute(client, one, refreshed);
        check(one.operations.equals(List.of(10, 10, 10)), "fresh verification invalidates the last ticket");
        send("", true);
        for (String fault : List.of("", "success", "reject", "drop", "tag", "binding", "wrong-key",
                "truncated", "replay", "seq", "kind", "bad-crc", "public", "changed-ip", "other-host",
                "error-offline", "error-duplicate", "error-busy", "error-clock", "error-uncertain")) {
            send(fault, false);
        }
        System.out.println(checks + " bridge client checks passed (in-memory peer, no network)");
    }
}
