package mx.x04g.remote;

import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.util.*;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Tests use only in-memory byte streams and synthetic signals. */
public class TransportTest {
    private static final String SECRET = "0123456789ABCDEF", ID = "example";
    private static final byte[] KEY = SECRET.getBytes(UTF_8);
    private static final String RF = b64("{\"ver\":\"2\",\"num\":1,\"lv\":[0],\"data0\":\"AQID\",\"feq\":0,\"study_feq\":\"433.92\"}");
    private static final String IR = testIR();
    private static int checks;

    static String b64(String s) { return Base64.getEncoder().encodeToString(s.getBytes(UTF_8)); }
    static String digest(byte[] b) throws Exception {
        StringBuilder result = new StringBuilder();
        for (byte v : MessageDigest.getInstance("SHA-256").digest(b))
            result.append(String.format(Locale.ROOT, "%02x", v & 255));
        return result.toString();
    }
    static String testIR() {
        ByteBuffer data = ByteBuffer.allocate(48).order(java.nio.ByteOrder.LITTLE_ENDIAN);
        for (int i = 0; i < 12; i++) data.putShort((short)500).putShort((short)1300);
        return Base64.getEncoder().encodeToString(data.array());
    }
    static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
        checks++;
    }
    static byte[] wire(int seq, int cmd, int ret, String msg, byte[] key) throws Exception {
        byte[] payload = msg.isEmpty() ? new byte[0] : L20.crypt(msg.getBytes(UTF_8), key, 1);
        boolean withHeader = cmd == 8 && payload.length > 0;
        int length = 12 + payload.length + (withHeader ? 15 : 0);
        ByteBuffer b = ByteBuffer.allocate(length + 16);
        b.putInt(0x55aa).putInt(seq).putInt(cmd).putInt(length).putInt(ret);
        if (withHeader) b.put("3.3".getBytes(UTF_8)).put(new byte[12]);
        b.put(payload).putInt(L20.crc(b.array(), b.position())).putInt(0xaa55);
        return b.array();
    }
    static byte[] response(int seq, int cmd, String msg) throws Exception {
        return wire(seq, cmd, 0, msg, KEY);
    }
    static JSONObject decodeRequest(byte[] b) throws Exception {
        check(ByteBuffer.wrap(b).getInt(8) == 7, "expected CONTROL");
        check(ByteBuffer.wrap(b).getInt(b.length - 8) == L20.crc(b, b.length - 8), "request CRC");
        String json = new String(L20.crypt(Arrays.copyOfRange(b, 31, b.length - 8), KEY, 2), UTF_8);
        return new JSONObject(new JSONObject(json).getJSONObject("dps").getString("201"));
    }
    static class Mock extends Socket implements L20.Local {
        final ByteArrayOutputStream replies = new ByteArrayOutputStream();
        final List<byte[]> writes = new ArrayList<>();
        final InetAddress ip;
        final L20 module;
        int opened;
        int inputOffset;
        boolean delay = true;
        boolean idle;
        boolean noDelay;
        int connectTimeout;
        Mock() throws Exception {
            ip = InetAddress.getByAddress(new byte[]{(byte)192,(byte)168,1,20});
            module = new L20(this,ID,SECRET);
            module.seq = 22;
        }
        public Socket tcp() { opened++; return this; }
        public boolean accepts(InetAddress a) { return ip.equals(a); }
        public void bind(DatagramSocket s) { throw new AssertionError("no UDP permitted"); }
        @Override public void connect(SocketAddress remote, int timeout) {
            check(new InetSocketAddress(ip,6668).equals(remote), "private host only");
            connectTimeout = timeout;
        }
        @Override public void setTcpNoDelay(boolean enabled) { noDelay = enabled; }
        @Override public void close() {}
        @Override public void setSoTimeout(int t) {}
        @Override public OutputStream getOutputStream() {
            return new OutputStream() {
                public void write(int n) { throw new AssertionError(); }
                public void write(byte[] p) { writes.add(p); }
            };
        }
        @Override public InputStream getInputStream() {
            return new InputStream() {
                public int read() { throw new AssertionError(); }
                public int read(byte[] dest,int off,int count) throws IOException {
                    if (inputOffset > 0 && delay) {delay=false;throw new SocketTimeoutException();}
                    int n = Math.min(3,Math.min(count,replies.size()-inputOffset));
                    if (n == 0 && idle) {
                        java.util.concurrent.locks.LockSupport.parkNanos(1_000_000L);
                        throw new SocketTimeoutException();
                    }
                    if (n == 0) return -1;
                    System.arraycopy(replies.toByteArray(),inputOffset,dest,off,n);
                    inputOffset += n;
                    return n;
                }
            };
        }
        String send() throws Exception {return module.run(ip,true,null,RF,4,()->{});}
    }

    private static Mock receiver(byte[]... packets) throws Exception {
        Mock m = new Mock();
        m.idle = true;
        for (byte[] packet : packets) m.replies.write(packet);
        return m;
    }

    private static void listenOnly(Mock m) throws Exception {
        check(m.opened == 1 && m.writes.size() == 2, "single observation, start and exit only");
        String[] commands = {"rf_study", "rfstudy_exit"};
        for (int i = 0; i < commands.length; i++) {
            JSONObject op = decodeRequest(m.writes.get(i));
            check(op.length() == 4 && commands[i].equals(op.getString("control"))
                && "433.92".equals(op.getString("study_feq"))
                && "sub_2g".equals(op.getString("rf_type")) && "2".equals(op.getString("ver")),
                "receive-only RF study with fixed frequency");
        }
    }

    private static void observed(String expected, byte[]... replies) throws Exception {
        Mock m = receiver(replies);
        int[] starts = {0};
        String result = m.module.observe433(m.ip, 100, () -> {
            starts[0]++;
            check(m.writes.size() == 1 && m.inputOffset == 0, "ready follows write, precedes reads");
        });
        check(starts[0] == 1 && expected.equals(result), "wanted " + expected + ", got " + result);
        listenOnly(m);
    }

    private static void observationError(Mock m, boolean cancel, String reason) throws Exception {
        try {
            m.module.observe433(m.ip, 100, () -> m.module.cancel = cancel);
            throw new AssertionError("required observation failure: " + reason);
        } catch (IOException e) {
            check(e.getMessage().contains(reason), "distinguish " + reason + " from idle observation");
        }
        listenOnly(m);
    }

    private static byte[] report(String extra) throws Exception {
        String code = b64("{\"ver\":\"2\",\"num\":1,\"lv\":[1],\"data0\":\"AQID\"" + extra + "}");
        return response(0, 8, "{\"dps\":{\"202\":\"" + code + "\"}}");
    }

    private static void testObservation() throws Exception {
        byte[] ack = response(23, 7, "");
        observed("capture", ack, response(0, 8, "{\"data\":{\"dps\":{\"202\":\"" + IR + "\",\"2\":\"" + RF + "\"}}}"));
        observed("capture", report(",\"feq\":433.92"));
        observed("unspecified", report(""));
        observed("unspecified", ack, report(",\"study_feq\":\"0\",\"feq\":0"));
        observed("other", report(",\"study_feq\":433.92,\"feq\":315"));
        observed("other", report(",\"study_feq\":\"315.00\""));
        observed("none", ack, response(0, 8, "{\"dps\":{\"202\":\"" + IR + "\"}}"));
        observed("none", response(23, 7, "{\"success\":true}"));
        observed("unconfirmed", response(22, 7, ""), response(23, 8, "{\"success\":true}"));
        observed("unconfirmed");
        observationError(receiver(), true, "cancelada");
        observationError(receiver(response(23, 7, "{\"success\":false}")), false, "rechazó");
        observationError(receiver(wire(23, 7, 1, "", KEY)), false, "rechazó");
        observationError(receiver(response(23, 7, "json data unvalid")), false, "rechazó");
        observationError(new Mock(), false, "cerró");
        observationError(receiver(ack, Arrays.copyOf(ack, 7)), false, "incompleta");
        observationError(receiver(ack, Arrays.copyOf(ack, 18)), false, "incompleta");
        byte[] bad = ack.clone();
        bad[21] ^= 1;
        observationError(receiver(bad), false, "incorrecta");
        Mock m = receiver();
        for (int duration : new int[]{0, -1, 30001}) {
            try {
                m.module.observe433(m.ip, duration, () -> {});
                throw new AssertionError("invalid duration");
            } catch (IOException e) {
                check(m.opened == 0 && m.writes.isEmpty(), "reject invalid window before opening a socket");
            }
        }
    }

    public static void main(String[] args) throws Exception {
        Mock m = new Mock();
        // Known answers verified with the Windows L20Transport.Encode and VectorCheck.
        // The '?' field places a '/' inside the Base64 body, including on Android.
        String slashFixture = b64("{\"ver\":\"2\",\"num\":1,\"lv\":[0],\"data0\":\"AQID\",\"feq\":0,\"study_feq\":\"433.92\",\"note\":\"?\"}");
        check(slashFixture.contains("/"),"forward slash in synthetic signal");
        m.module.seq = 0;
        byte[] query = m.module.frame(null,1717171717L);
        check(digest(query).equals("3893876176bd8ea740c75389256d41ddc700634429b805d066b7dd1fd3b2089f"),"exact Windows query frame");
        byte[] control = m.module.frame(L20.transmit(true,slashFixture,4),1717171717L);
        check(digest(control).equals("19fc8adac1fa2b00dd20182b122d19e2965004221c4cafae328305f2f511dd32"),"exact Windows four-pulse request frame");
        check(decodeRequest(control).getJSONObject("key1").getString("code").equals(slashFixture),"preserve original Base64");
        m = new Mock();
        m.replies.write(response(23,10,"{\"success\":true}"));
        check(m.ip.equals(m.module.locate("192.168.1.20",false,750)),"widget validates cached address");
        check(m.connectTimeout>0 && m.connectTimeout<=750 && m.noDelay,"bounded connection with TCP_NODELAY");
        m.replies.write(response(24,7,""));
        check(m.send().contains("recibió") && m.writes.size()==2,"one query and one control");
        check(decodeRequest(m.writes.get(1)).getJSONObject("key1").getInt("times")==4,"four bursts in one message");
        check(L20.transmit(true,RF,1).getJSONObject("key1").getInt("times")==1,"respect unrelated remote settings");
        m = new Mock();
        try { m.module.locate("192.168.1.20",false,0); throw new AssertionError(); }
        catch (SocketTimeoutException expected) {check(m.opened==0,"expired widget budget cannot open socket");}
        byte[] k = MessageDigest.getInstance("MD5").digest("yGAdlopoPVldABfn".getBytes(UTF_8));
        byte[] ann = wire(0,19,0,"{\"ip\":\"192.168.1.20\",\"gwId\":\"example\"}",k);
        check(m.module.matchesAnnouncement(m.ip,ann,k),"valid discovery");
        check(!m.module.matchesAnnouncement(m.ip,wire(0,19,0,"{\"ip\":\"192.168.1.21\",\"gwId\":\"example\"}",k),k),"wrong IP");
        check(!m.module.matchesAnnouncement(m.ip,wire(0,19,0,"{\"ip\":\"192.168.1.20\",\"gwId\":\"unrelated\"}",k),k),"wrong ID");
        check(!m.module.verify(InetAddress.getByAddress(new byte[]{1,2,3,4})) && m.opened == 0,"forbid public IP");
        m.replies.write(response(23,10,"json obj data unvalid"));
        check(m.module.locate("192.168.1.20",false).equals(m.ip),"cached IP with decrypted query rejection");
        m = new Mock();
        m.replies.write(wire(23,10,1,"json obj data unvalid",KEY));
        check(m.module.verify(m.ip),"L20 cold boot encrypted query rejection");
        for (byte[] unexpected : new byte[][]{
                wire(23,10,1,"",KEY),
                wire(23,10,1,"unrecognized",KEY),
                wire(23,10,1,"{\"success\":true}",KEY),
                wire(23,10,1,"json obj data unvalid","1234567890ABCDEF".getBytes(UTF_8)),
                wire(23,10,2,"json obj data unvalid",KEY),
                wire(23,8,1,"json obj data unvalid",KEY),
                wire(24,10,1,"json obj data unvalid",KEY)}) {
            m = new Mock();
            m.replies.write(unexpected);
            check(!m.module.verify(m.ip),"unrelated rejection cannot verify the L20");
        }
        m = new Mock();
        m.replies.write(wire(23,7,1,"json obj data unvalid",KEY));
        check(m.send().contains("rechazó") && m.writes.size()==1,"cold boot exception never applies to transmission");
        m = new Mock();
        m.replies.write(response(23,10,"{\"dps\":{},\"devId\":\"other\"}"));
        check(!m.module.verify(m.ip),"invalid device ID");

        check(RF.equals(L20.candidate(true,RF)),"RF v2");
        check(IR.equals(L20.candidate(false,"1"+IR)),"IR prefix and 24 pulses");
        check(L20.candidate(false,RF)==null && L20.candidate(true,IR)==null,"wrong signal kind");
        check(L20.candidate(true,b64("{\"ver\":2,\"num\":2,\"lv\":[0],\"data0\":\"AA==\"}"))==null,"invalid RF");
        check(L20.transmit(false,IR,1).getString("key1").equals("1"+IR),"IR encoding");

        m = new Mock();
        m.replies.write(response(22,7,""));
        m.replies.write(response(23,8,"{\"dps\":{}}"));
        m.replies.write(response(23,7,"{\"success\":false}"));
        check(m.send().contains("rechazó"),"only matching ACK counts");
        check(m.writes.size()==1 && m.opened==1,"no retries");
        JSONObject op = decodeRequest(m.writes.get(0));
        check(op.getString("control").equals("rfstudy_send") && op.getInt("feq")==0
            && op.getJSONObject("key1").getInt("times")==4 && op.getJSONObject("key1").getString("code").equals(RF), "RF replay format");
        m = new Mock();
        m.replies.write(response(23,7,""));
        check(m.send().contains("recibió"),"valid empty ACK");
        m = new Mock();
        m.replies.write(wire(23,7,1,"",KEY));
        check(m.send().contains("rechazó"),"nonzero return code");
        m = new Mock();
        byte[] bad = response(23,7,"");
        bad[21] ^= 1;
        m.replies.write(bad);
        check(m.send().contains("incierto") && m.writes.size()==1,"wrong CRC");
        m = new Mock();
        check(m.send().contains("incierto") && m.writes.size()==1,"disconnect after single write");
        m = new Mock();
        try {m.module.run(m.ip,true,null,RF,7,()->{});throw new AssertionError();}
        catch (IOException e) {check(m.opened==0 && m.writes.isEmpty(),"bad repetition count");}

        for (boolean rf : new boolean[]{true,false}) {
            m = new Mock();
            m.replies.write(response(23,7,""));
            m.replies.write(response(0,8,"{\"dps\":{\"202\":\""+(rf?IR:RF)+"\"}}"));
            m.replies.write(response(0,8,"{\"data\":{\"dps\":{\"202\":\"invalid\",\"2\":\""+(rf?RF:IR)+"\"}}}"));
            String got = m.module.run(m.ip,rf,"0",null,1,()->{});
            check(got.equals(rf?RF:IR),"nested fallback capture");
            check(m.writes.size()==2,"start and cleanup");
            check(decodeRequest(m.writes.get(0)).getString("control").equals(rf?"rf_study":"study"),"start");
            check(decodeRequest(m.writes.get(1)).getString("control").equals(rf?"rfstudy_exit":"study_exit"),"exit");
        }
        final Mock cancelled = new Mock();
        try {cancelled.module.run(cancelled.ip,true,"433.92",null,1,()->cancelled.module.cancel=true);throw new AssertionError();}
        catch (IOException e) {check(cancelled.writes.size()==2,"cleanup on cancel");}
        check(decodeRequest(cancelled.writes.get(1)).getString("study_feq").equals("433.92"),"preserve selected frequency");
        testObservation();
        System.out.println(checks+" checks passed (synthetic, offline)");
    }
}
