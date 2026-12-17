package mx.x04g.remote;

import java.io.IOException;
import java.net.URI;
import java.net.URL;
import java.net.MalformedURLException;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Only an HTTPS origin supplied by the owner. No DNS lookups during parsing. */
final class RemoteEndpoint {
    private static final Pattern INPUT=Pattern.compile(
        "(?i)^(?:https://)?([a-z0-9.-]{3,253})(?::([0-9]{1,5}))?(?:/|/v1/l20/?)?$");
    final String origin,host;
    private RemoteEndpoint(String host,int port){
        this.host=host;
        this.origin="https://"+host+(port==443?"":":"+port);
    }
    URL url() throws MalformedURLException {return URI.create(origin+"/v1/l20").toURL();}
    static RemoteEndpoint parse(String input)throws IOException {
        if(input==null || input.length()>320 || input.matches("(?s).*\\p{Cntrl}.*"))
            throw invalid();
        Matcher m=INPUT.matcher(input.trim());
        if(!m.matches())throw invalid();
        String hostname=m.group(1).toLowerCase(Locale.ROOT);
        String[] labels=hostname.split("\\.",-1);
        if(labels.length<2 || !labels[labels.length-1].matches("[a-z]{2,63}")
                || hostname.matches(".*\\.(local|localhost|lan|localdomain|internal|home|onion)$")
                || hostname.equals("home.arpa") || hostname.endsWith(".home.arpa"))throw invalid();
        for(String label:labels)
            if(!label.matches("[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"))throw invalid();
        int port=m.group(2)==null?443:Integer.parseInt(m.group(2));
        if(port<1||port>65535)throw new IOException("El puerto debe estar entre 1 y 65535.");
        return new RemoteEndpoint(hostname,port);
    }
    private static IOException invalid(){
        return new IOException("Usa un dominio HTTPS y, si hace falta, un puerto. Por ejemplo, https://casa.example.org:8443.");
    }
}

