package mx.x04g.remote;

import java.io.IOException;
import java.util.*;
import org.json.JSONArray;

public final class HomeNetworksTest {
    private static int checks;
    static void require(boolean v) { checks++; if(!v)throw new AssertionError("Rule "+checks); }
    static void reject(List<?> data)throws Exception{
        try { HomeNetworks.validate(data);throw new AssertionError("Invalid SSID accepted"); }
        catch(IOException expected){checks++;}
    }
    public static void main(String[] args)throws Exception{
        List<String> names=Arrays.asList("Mi casa","Mi casa 5 GHz","Casa de José","Red ","casa");
        require(HomeNetworks.stored(new JSONArray(names).toString()).equals(names));
        require(HomeNetworks.stored("").isEmpty());
        for(String name:names){
            require(HomeNetworks.ssid("\""+name+"\"").equals(name));
            require(HomeNetworks.preferDirect(names,name,true));
        }
        require(HomeNetworks.ssid("<unknown ssid>").isEmpty());
        require(HomeNetworks.ssid(null).isEmpty());
        require(HomeNetworks.ssid("\"\"").isEmpty());
        require(!HomeNetworks.preferDirect(names,"Red",true));
        require(!HomeNetworks.preferDirect(names,"Mi Casa",true));
        require(!HomeNetworks.preferDirect(names,"Aeropuerto",true));
        require(HomeNetworks.preferDirect(names,"Aeropuerto",false));
        require(HomeNetworks.preferDirect(Collections.emptyList(),"Aeropuerto",true));
        require(HomeNetworks.preferDirect(names,"",true));
        require(HomeNetworks.preferDirect(names,null,true));
        require(HomeNetworks.validate(List.of("á".repeat(16))).size()==1);
        reject(List.of("á".repeat(17)));
        reject(List.of("A".repeat(33)));
        reject(List.of("WiFi","WiFi"));
        reject(List.of("  "));
        reject(List.of("foo\nWiFi"));
        reject(List.of(1));
        reject(null);
        List<String> many=new ArrayList<>();
        for(int i=0;i<32;i++)many.add("Home"+i);
        require(HomeNetworks.validate(many).equals(many));
        many.add("otra");
        reject(many);
        System.out.println(checks+" WiFi selection checks passed (offline)");
    }
}

