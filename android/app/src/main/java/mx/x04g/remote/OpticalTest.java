package mx.x04g.remote;

import java.util.Base64;
import java.security.SecureRandom;

/** A fresh optical challenge per session. No stored remote or appliance command. */
final class OpticalTest {
    static int[] challenge() {
        int[] p=new int[25];
        SecureRandom rng=new SecureRandom();
        p[0]=2550;
        for(int i=1;i<p.length;i++)p[i]=i%2==0?530:rng.nextBoolean()?1470:610;
        return p;
    }
    static boolean matches(int[] tx,String received){
        byte[] raw=Base64.getDecoder().decode(received);
        if(raw.length%2!=0 || raw.length/2<tx.length-1 || raw.length/2>tx.length+2)return false;
        int count=Math.min(tx.length,raw.length/2);
        for(int i=0;i<count;i++){
            int t=(raw[i*2]&255)|((raw[i*2+1]&255)<<8);
            if(Math.abs(tx[i]-t)>Math.max(240,tx[i]*0.25))return false;
        }
        return true;
    }
}
