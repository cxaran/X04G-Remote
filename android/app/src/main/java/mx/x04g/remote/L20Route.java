package mx.x04g.remote;

import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InterruptedIOException;
import java.net.InetAddress;
import java.net.SocketTimeoutException;
import java.nio.channels.ClosedByInterruptException;
import java.nio.file.FileSystemException;
import java.security.GeneralSecurityException;
import java.util.Locale;
import java.util.Objects;

/** Select a verified connection before doing anything that could change device state. */
final class L20Route {
    final L20 device;
    final InetAddress address;
    final boolean remote;

    L20Route(L20 device, InetAddress address, boolean remote) {
        this.device = Objects.requireNonNull(device);
        this.address = Objects.requireNonNull(address);
        this.remote = remote;
    }

    @FunctionalInterface
    interface Probe {
        // Identity check only. Load credentials before entering the selector.
        L20Route verify() throws Exception;
    }

    private static void checkInterrupted() throws InterruptedIOException {
        if (Thread.currentThread().isInterrupted()) {
            throw new InterruptedIOException("Operación cancelada.");
        }
    }

    private static boolean connectionFailure(IOException failure) {
        // L20.checkCancel currently throws a plain IOException. Also detect
        // cancellation and keystore errors nested inside a network wrapper.
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof InterruptedIOException && !(cause instanceof SocketTimeoutException)
                    || cause instanceof InterruptedException || cause instanceof ClosedByInterruptException
                    || cause instanceof RuntimeException || cause instanceof GeneralSecurityException
                    || cause instanceof FileSystemException || cause instanceof FileNotFoundException) {
                return false;
            }
            String text = cause.getMessage();
            if (text != null && text.toLowerCase(Locale.ROOT).contains("cancel")) return false;
        }
        return true;
    }

    // No command callback here. A write or a missing acknowledgement must
    // never trigger another route selection or a second send.
    static L20Route choose(Probe direct, Probe alternate) throws Exception {
        checkInterrupted();
        IOException localFailure;
        try {
            L20Route route = direct.verify();
            checkInterrupted();
            if (route != null) return route;
            localFailure = new IOException("No se pudo verificar el L20 en la red local.");
        } catch (IOException error) {
            if (!connectionFailure(error)) throw error;
            localFailure = error;
        }
        if (alternate == null) throw localFailure;
        checkInterrupted();
        try {
            L20Route route = alternate.verify();
            checkInterrupted();
            if (route == null) throw new IOException("El L20 no respondió a la verificación.");
            return route;
        } catch (IOException error) {
            if (!connectionFailure(error)) throw error;
            String detail = error.getMessage();
            if (detail == null || detail.trim().isEmpty()) detail = "Revisa la conexión remota.";
            IOException failed = new IOException(
                    "No se pudo verificar el L20 por la ruta alternativa. " + detail, error);
            failed.addSuppressed(localFailure);
            throw failed;
        }
    }

    /** Literal canonical RFC 1918 IPv4 only. Never resolve user input via DNS. */
    static InetAddress privateIp(String text) throws IOException {
        if (text != null && text.length() <= 15
                && text.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}")) {
            String[] parts = text.split("\\.");
            byte[] bytes = new byte[4];
            for (int i = 0; i < bytes.length; i++) bytes[i] = (byte) Integer.parseInt(parts[i]);
            InetAddress address = InetAddress.getByAddress(bytes);
            // Round-tripping also excludes overflowed octets and leading zeroes.
            if (address.isSiteLocalAddress() && address.getHostAddress().equals(text)) return address;
        }
        throw new IOException("Usa la dirección IPv4 privada del L20 en casa.");
    }
}
