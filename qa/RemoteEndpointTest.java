package mx.x04g.remote;

import java.io.IOException;
import java.net.URL;
import java.util.Locale;

/** URL parsing only. Never resolve hosts or compare URLs with URL.equals(). */
public final class RemoteEndpointTest {
    private static int checks;

    private static void check(boolean ok, String reason) {
        if (!ok) throw new AssertionError(reason);
        checks++;
    }

    private static void valid(String input, String host, int port) throws Exception {
        RemoteEndpoint endpoint = RemoteEndpoint.parse(input);
        String origin = "https://" + host + (port == 443 ? "" : ":" + port);
        check(host.equals(endpoint.host), "host: " + input);
        check(origin.equals(endpoint.origin), "origin: " + input);
        URL url = endpoint.url();
        check(url.toExternalForm().equals(origin + "/v1/l20"), "path: " + input);
        check(url.getProtocol().equals("https") && url.getHost().equals(host), "scheme: " + input);
        check(url.getPort() == (port == 443 ? -1 : port), "port: " + input);
        check(url.getQuery() == null && url.getRef() == null && url.getUserInfo() == null,
                "credentials or query leaked into origin");
        check(RemoteEndpoint.parse(endpoint.origin).origin.equals(origin), "saved endpoint changed");
        check(RemoteEndpoint.parse(url.toExternalForm()).origin.equals(origin), "duplicate path");
    }

    private static void invalid(String input) {
        try {
            RemoteEndpoint.parse(input);
            throw new AssertionError("unexpected endpoint accepted: " + input);
        } catch (IOException expected) {
            String message = expected.getMessage();
            check(message != null && !message.isBlank() && !message.contains("fake-token"),
                    "unsafe or empty diagnostic");
        }
    }

    public static void main(String[] args) throws Exception {
        valid("relay.test", "relay.test", 443);
        valid("  HTTPS://Bridge-2.TEST/   ", "bridge-2.test", 443);
        valid("Relay.Example:443", "relay.example", 443);
        valid("https://relay.example:00443/v1/l20", "relay.example", 443);
        valid("https://A1.B2.Test:8443/v1/l20/", "a1.b2.test", 8443);
        valid("a.test:1", "a.test", 1);
        valid("https://a.test:65535/", "a.test", 65535);
        valid("a.test:00080", "a.test", 80);
        valid("lab-02.internal-segment.example/v1/l20", "lab-02.internal-segment.example", 443);
        String label = "a".repeat(63);
        String longest = (label + ".").repeat(3) + "b".repeat(56) + ".test";
        check(longest.length() == 253, "invalid test fixture");
        valid(longest, longest, 443);
        invalid("b" + longest);
        invalid(longest.replaceFirst("b", "bb"));
        invalid(label + "a.test");
        Locale saved = Locale.getDefault();
        try {
            Locale.setDefault(Locale.forLanguageTag("tr-TR"));
            valid("HTTPS://IR.BRIDGE.TEST:9443", "ir.bridge.test", 9443);
        } finally {
            Locale.setDefault(saved);
        }
        for (String bad : new String[]{
                null, "", " ", "https://", "https://:443", "https:///", "://a.test",
                "http://a.test", "file:///a.test", "ftp://a.test", "ws://a.test", "//a.test",
                "https://https://a.test", "https:/a.test", "https:\\\\a.test", "a.test\\v1\\l20",
                "local", "localhost", "printer", "a.local", "a.localhost", "a.lan", "a.home",
                "a.internal", "a.localdomain", "home.arpa", "a.B.HOME.ARPA", "a.onion",
                "127.0.0.1", "192.168.0.42:8443", "https://192.0.2.1/", "2130706433", "::1",
                "[::1]:8443", "https://[2001:db8::1]/", "a.test.", ".a.test", "a..test",
                "-a.test", "a-.test", "a.-b.test", "_a.test", "a.t", "a.t3", "a.123",
                "a*.test", "é.test", "a。test", "a%2etest", "a test", "a.test:443:80",
                "a.test:", "a.test:0", "a.test:00000", "a.test:65536", "a.test:99999",
                "a.test:000443", "a.test:-1", "a.test:+443", "a.test: 443", "a.test:4x",
                "user@a.test", "https://user:fake-token@a.test", "a.test@b.test:443",
                "a.test/?key=fake-token", "a.test#fake-token", "a.test/v1/l20?target=b.test",
                "a.test//", "a.test/api", "a.test/v1/l20//", "a.test/v1/l200", "a.test/v2/l20",
                "a.test/v1/../l20", "a.test/%2f", "a.test//b.test/v1/l20",
                " a.test\t", "a.test\n", "a.test\r\nHost: b.test", "a.test\u0000", "a.test\u007f",
                " ".repeat(320) + "a.test",
        }) invalid(bad);
        System.out.println(checks + " endpoint checks passed (URL parsing, no network)");
    }
}
