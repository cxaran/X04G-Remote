package mx.x04g.remote;

import org.json.JSONObject;
import java.net.*;
import java.io.*;
import java.nio.ByteBuffer;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Arrays;
import javax.crypto.*;
import javax.crypto.spec.*;
import javax.net.ssl.HttpsURLConnection;
import static java.nio.charset.StandardCharsets.UTF_8;

/** The endpoint is owner-configured. No redirects or automatic replay. */
final class BridgeClient implements L20.Local {
    private static final byte[] MAGIC="X4G2".getBytes(UTF_8);
    private static final SecureRandom RNG=new SecureRandom();
    private final byte[] requestAAD, responseAAD;
    interface Post { byte[] exchange(byte[] body) throws Exception; }
    private final SecretKeySpec request, response;
    private final Post post;
    private final L20 device;
    private L20Route ticket;
    private long until;

    BridgeClient(String id,String key,RemoteEndpoint endpoint,boolean widget) throws Exception {
        this(id,key,endpoint,body->https(endpoint,body,widget));
    }
    BridgeClient(String id,String key,RemoteEndpoint endpoint,Post post) throws Exception {
        this.post=post;
        requestAAD=("X04G-REQ-2|"+endpoint.host).getBytes(UTF_8);
        responseAAD=("X04G-RES-2|"+endpoint.host+"|").getBytes(UTF_8);
        device=new L20(this,id,key);
        request=derive(id,key,"request");
        response=derive(id,key,"response");
    }
    private static SecretKeySpec derive(String id,String key,String direction)throws Exception{
        Mac h=Mac.getInstance("HmacSHA256");
        h.init(new SecretKeySpec(key.getBytes(UTF_8),"HmacSHA256"));
        return new SecretKeySpec(h.doFinal(("X04G-L20-2|"+direction+"|"+id).getBytes(UTF_8)),"AES");
    }
    private static byte[] https(RemoteEndpoint endpoint,byte[] body, boolean widget) throws IOException {
        HttpsURLConnection c=(HttpsURLConnection)endpoint.url().openConnection();
        try {
            c.setInstanceFollowRedirects(false);
            c.setUseCaches(false);
            c.setDoOutput(true);
            c.setRequestMethod("POST");
            c.setConnectTimeout(widget?1450:3500);
            c.setReadTimeout(widget?2650:5500);
            c.setRequestProperty("Content-Type","application/octet-stream");
            c.setRequestProperty("Accept-Encoding","identity");
            c.setRequestProperty("Cache-Control","no-store");
            c.setFixedLengthStreamingMode(body.length);
            try(OutputStream out=c.getOutputStream()){out.write(body);}
            int status=c.getResponseCode();
            if(status!=200)throw new IOException(status==404
                ?"El puente no reconoció el perfil o la dirección."
                :"El servidor no está disponible (HTTP "+status+").");
            if(!"application/octet-stream".equalsIgnoreCase(c.getContentType()))
                throw new IOException("La dirección no devolvió una respuesta de X04G.");
            try(InputStream in=c.getInputStream();ByteArrayOutputStream buf=new ByteArrayOutputStream()){
                byte[] b=new byte[4096];
                for(int n;(n=in.read(b))!=-1;){
                    if(n+buf.size()>90000)throw new IOException("Respuesta del puente demasiado larga.");
                    buf.write(b,0,n);
                }
                return buf.toByteArray();
            }
        }catch(SocketTimeoutException e){throw new IOException("El servidor tardó demasiado en responder.");}
        catch(UnknownHostException e){throw new IOException("No se pudo localizar la dirección del servidor.");}
        catch(javax.net.ssl.SSLException e){throw new IOException("Falló la conexión segura con el servidor.");}
        finally{c.disconnect();}
    }

    private JSONObject exchange(byte[] frame)throws Exception {
        byte[] nonce=new byte[12];RNG.nextBytes(nonce);
        byte[] plain=new JSONObject().put("time",System.currentTimeMillis()/1000)
            .put("frame",Base64.getEncoder().encodeToString(frame)).toString().getBytes(UTF_8);
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE,request,new GCMParameterSpec(128,nonce));
        cipher.updateAAD(requestAAD);
        byte[] wire=ByteBuffer.allocate(32+plain.length).put(MAGIC).put(nonce).put(cipher.doFinal(plain)).array();
        byte[] reply=post.exchange(wire);
        if(reply==null||reply.length<=28||reply.length>90000)throw new IOException("Respuesta incompleta del puente.");
        cipher.init(Cipher.DECRYPT_MODE,response,new GCMParameterSpec(128,Arrays.copyOf(reply,12)));
        cipher.updateAAD(responseAAD);
        cipher.updateAAD(nonce);
        JSONObject result=new JSONObject(new String(cipher.doFinal(reply,12,reply.length-12),UTF_8));
        if(result.has("error")){
            String error=result.optString("error","");
            switch(error){
                case "busy":throw new IOException("El puente está ocupado.");
                case "clock":throw new IOException("Revisa la hora automática del teléfono y del servidor.");
                case "offline":throw new IOException("El servidor no pudo verificar la dirección del L20 en casa.");
                case "duplicate":throw new IOException("El servidor descartó una solicitud repetida.");
                default:throw new IOException("El servidor no recibió una respuesta válida del L20.");
            }
        }
        return result;
    }
    synchronized L20Route probe()throws IOException {
        ticket=null;
        try{
            JSONObject reply=exchange(device.frame(null));
            InetAddress ip=L20Route.privateIp(reply.getString("ip"));
            if(!device.verifiedReply(Base64.getDecoder().decode(reply.getString("frame"))))
                throw new IOException("La respuesta no corresponde a tu L20.");
            until=L20.now()+14000;
            return ticket=new L20Route(device,ip,true);
        }catch(IOException e){throw e;}
        catch(Exception e){throw new IOException("No se pudo autenticar la respuesta del servidor o del L20.");}
    }
    synchronized String send(L20Route route,boolean rf,String code,int times)throws Exception {
        if(route==null||route!=ticket||L20.now()>=until)
            throw new IOException("La verificación del L20 caducó. No se envió la orden.");
        ticket=null;
        byte[] frame=device.frame(L20.transmit(rf,code,times));
        try{
            JSONObject reply=exchange(frame);
            if(!route.address.equals(L20Route.privateIp(reply.getString("ip"))))return L20.UNCERTAIN;
            return device.controlReply(Base64.getDecoder().decode(reply.getString("frame")));
        }catch(Exception unknown){return L20.UNCERTAIN;}
    }
    // This transport cannot initiate discovery or send raw TCP even on a bad route.
    public boolean accepts(InetAddress a){return false;}
    public Socket tcp() throws IOException{throw new IOException("Ruta remota sin TCP directo.");}
    public void bind(DatagramSocket s)throws IOException{throw new IOException("Descubrimiento solo en casa.");}
}

