package mx.x04g.remote;
import java.util.*;
import java.nio.*;
public class OpticalTestCheck {
 public static void main(String[] args){
  int[] p=OpticalTest.challenge();
  ByteBuffer b=ByteBuffer.allocate(p.length*2).order(ByteOrder.LITTLE_ENDIAN);
  for(int t:p)b.putShort((short)(t+90));
  if(!OpticalTest.matches(p,Base64.getEncoder().encodeToString(b.array())))throw new AssertionError();
  b.putShort(4,(short)1800);
  if(OpticalTest.matches(p,Base64.getEncoder().encodeToString(b.array())))throw new AssertionError();
  System.out.println("Optical test OK");
 }
}
