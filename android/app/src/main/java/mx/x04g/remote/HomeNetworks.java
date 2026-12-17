package mx.x04g.remote;

import java.io.IOException;
import java.util.*;
import org.json.JSONArray;
import static java.nio.charset.StandardCharsets.UTF_8;

/** SSIDs describe routing preference only. They are never proof of identity. */
final class HomeNetworks {
    private HomeNetworks(){}
    static List<String> validate(List<?> raw)throws IOException{
        if(raw==null||raw.size()>32)throw new IOException("Guarda hasta 32 redes.");
        Set<String> values=new LinkedHashSet<>();
        for(Object item:raw){
            if(!(item instanceof String))throw new IOException("Red no válida.");
            String s=(String)item;
            if(s.trim().isEmpty()||s.getBytes(UTF_8).length>32||s.matches("(?s).*\\p{Cntrl}.*")||!values.add(s))
                throw new IOException("Revisa los nombres de las redes.");
        }
        return new ArrayList<>(values);
    }
    static List<String> stored(String json)throws Exception{
        if(json==null||json.isEmpty())return Collections.emptyList();
        JSONArray a=new JSONArray(json);
        List<Object> values=new ArrayList<>();
        for(int i=0;i<a.length();i++)values.add(a.get(i));
        return validate(values);
    }
    static String ssid(String raw){
        if(raw==null||raw.equals("<unknown ssid>"))return "";
        if(raw.length()>1&&raw.startsWith("\"")&&raw.endsWith("\""))
            raw=raw.substring(1,raw.length()-1);
        try{return validate(Collections.singletonList(raw)).get(0);}
        catch(IOException e){return "";}
    }
    // Without location access (e.g. a widget running in the background)
    // retain verified local discovery. Never cache a previous network as current.
    static boolean preferDirect(List<String> names,String actual,boolean alternate){
        return !alternate || names.isEmpty() || actual==null || actual.isEmpty() || names.contains(actual);
    }
}

