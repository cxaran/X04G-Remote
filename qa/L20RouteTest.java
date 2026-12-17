package mx.x04g.remote;

import java.io.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.nio.channels.ClosedByInterruptException;
import java.nio.file.AccessDeniedException;
import java.security.InvalidKeyException;
import java.util.Base64;
import java.util.concurrent.CancellationException;
import javax.crypto.AEADBadTagException;

/** Offline JVM tests. Neither discovery nor a real TCP connection is allowed. */
public final class L20RouteTest {
    private static int checks;

    private static void check(boolean ok, String why) {
        if (!ok) throw new AssertionError(why);
        checks++;
    }

    private static final class MemoryTransport extends Socket implements L20.Local {
        int opens, writes;
        final InetAddress address;
        MemoryTransport(String ip) throws Exception { address = L20Route.privateIp(ip); }
        L20Route route(boolean remote) {
            return new L20Route(new L20(this, "demo", "0".repeat(16)), address, remote);
        }
        public boolean accepts(InetAddress ip) { return address.equals(ip); }
        public Socket tcp() { opens++; return this; }
        public void bind(DatagramSocket ignored) { throw new AssertionError("UDP"); }
        @Override public void connect(SocketAddress target, int timeout) {
            check(new InetSocketAddress(address, 6668).equals(target), "unexpected target");
        }
        @Override public void setSoTimeout(int t) {}
        @Override public void setTcpNoDelay(boolean b) {}
        @Override public void close() {}
        @Override public InputStream getInputStream() { return new ByteArrayInputStream(new byte[0]); }
        @Override public OutputStream getOutputStream() {
            return new OutputStream() {
                public void write(int b) { throw new AssertionError("partial write"); }
                public void write(byte[] b) {
                    check(ByteBuffer.wrap(b).getInt(8) == 7, "expected a synthetic CONTROL only");
                    writes++;
                }
            };
        }
    }

    private static L20Route.Probe unexpected() {
        return () -> { throw new AssertionError("unexpected probe"); };
    }

    private static void privateIp() throws Exception {
        for (String ip : new String[]{"10.0.0.1", "10.255.255.254", "172.16.0.1",
                "172.31.255.254", "192.168.0.77", "192.168.255.254"}) {
            InetAddress parsed = L20Route.privateIp(ip);
            check(parsed instanceof Inet4Address && parsed.getHostAddress().equals(ip), ip);
        }
        for (String ip : new String[]{null, "", " ", "localhost", "l20.home", "192.168.0.77.",
                "10.1.2", "10.1.2.3.4", "10.1.2.-1", "10.1.2.+1", "10.1.2.256", "266.0.0.1",
                "10..2.3", "010.1.2.3", "192.168.0.077", "10.2.3.4\n", "10.2.3.4 ",
                " 10.2.3.4", "10.2.3.4:6668", "192.168.0.0/24", "::ffff:10.1.2.3",
                "0.0.0.0", "127.0.0.1", "169.254.1.1", "100.64.0.1", "172.15.255.255",
                "172.32.0.0", "192.169.1.2", "192.0.2.1", "224.0.0.1", "255.255.255.255"}) {
            try {
                L20Route.privateIp(ip);
                throw new AssertionError("accepted " + ip);
            } catch (IOException expected) { check(expected.getMessage() != null, "IP error"); }
        }
    }

    private static void selection(L20Route direct, L20Route alternate) throws Exception {
        check(L20Route.choose(() -> direct, unexpected()) == direct, "prefer LAN");
        check(L20Route.choose(() -> direct, null) == direct, "LAN only");
        check(!direct.remote && alternate.remote, "route labels");
        IOException unavailable = new IOException("Red local sin respuesta.");
        try {
            L20Route.choose(() -> { throw unavailable; }, null);
            throw new AssertionError("disabled");
        } catch (IOException error) { check(error == unavailable, "preserve direct error"); }
        try {
            L20Route.choose(() -> null, null);
            throw new AssertionError("unverified");
        } catch (IOException error) { check(error.getMessage().contains("local"), "null direct"); }
        for (IOException failure : new IOException[]{null, unavailable, new NoRouteToHostException(),
                new SocketTimeoutException(), new IOException(new SocketTimeoutException())}) {
            StringBuilder order = new StringBuilder();
            L20Route candidate = L20Route.choose(() -> {
                order.append("L");
                if (failure != null) throw failure;
                return null;
            }, () -> { order.append("R"); return alternate; });
            check(candidate == alternate && order.toString().equals("LR"), "probe order");
        }
        IOException vpn = new IOException("VPN desconectada.");
        try {
            L20Route.choose(() -> { throw unavailable; }, () -> { throw vpn; });
            throw new AssertionError("both failed");
        } catch (IOException error) {
            check(error.getCause() == vpn && error.getMessage().contains(vpn.getMessage()), "VPN error");
            check(error.getSuppressed().length == 1 && error.getSuppressed()[0] == unavailable, "LAN error");
        }
        try {
            L20Route.choose(() -> null, () -> null);
            throw new AssertionError("unverified alternate");
        } catch (IOException error) { check(error.getMessage().contains("alternativa"), "null alternate"); }
    }

    private static void stop() throws Exception {
        for (Exception failure : new Exception[]{new IllegalStateException(), new SecurityException(),
                new InvalidKeyException(), new AEADBadTagException(), new CancellationException(),
                new InterruptedException(), new InterruptedIOException(), new ClosedByInterruptException(),
                new IOException("Operación cancelada."), new IOException("Cancelado"),
                new FileNotFoundException(), new AccessDeniedException("demo"),
                new IOException(new SecurityException()), new IOException(new InvalidKeyException()),
                new IOException(new InterruptedIOException()), new IOException(new CancellationException())}) {
            try {
                L20Route.choose(() -> { throw failure; }, unexpected());
                throw new AssertionError("expected original exception");
            } catch (Exception error) { check(error == failure, "terminal failure " + failure); }
        }
        try {
            L20Route.choose(() -> { Thread.currentThread().interrupt(); return null; }, unexpected());
            throw new AssertionError("interrupted thread");
        } catch (InterruptedIOException expected) {
            check(Thread.currentThread().isInterrupted(), "preserve interrupt");
        } finally { Thread.interrupted(); }
    }

    private static void missingAck(boolean useAlternate) throws Exception {
        MemoryTransport local = new MemoryTransport("192.168.0.77");
        MemoryTransport vpn = new MemoryTransport("192.168.0.77");
        StringBuilder probes = new StringBuilder();
        L20Route route = L20Route.choose(() -> {
            probes.append("L");
            return useAlternate ? null : local.route(false);
        }, () -> { probes.append("R"); return vpn.route(true); });
        check(local.opens + vpn.opens == 0, "selection alone cannot send");
        String sample = Base64.getEncoder().encodeToString(new byte[]{50,0,50,0,50,0,50,0,50,0,50,0});
        String outcome = route.device.run(route.address, false, "0", sample, 1, unexpectedReady());
        check(outcome.contains("incierto"), "lost ACK");
        check(local.opens + vpn.opens == 1 && local.writes + vpn.writes == 1, "no resend");
        check(vpn.writes == (useAlternate ? 1 : 0), "selected route only");
        check(probes.toString().equals(useAlternate ? "LR" : "L"), "no fallback after send");
    }

    private static Runnable unexpectedReady() {
        return () -> { throw new AssertionError("unexpected learning"); };
    }

    public static void main(String[] args) throws Exception {
        privateIp();
        selection(new MemoryTransport("10.1.2.3").route(false),
                  new MemoryTransport("10.1.2.3").route(true));
        stop();
        missingAck(false);
        missingAck(true);
        System.out.println(checks + " route checks passed (synthetic, offline)");
    }
}
