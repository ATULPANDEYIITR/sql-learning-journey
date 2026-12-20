import java.util.*;
/** Day 116: Database Backup and Recovery. Compile: javac Day116Demo.java */
public class Day116Demo{
 record Order(int id,int customer,String region,String product,int qty,double price,double cost){}
 static final String SQL=undefined;
 static final List<Order> DATA=List.of(
new Order(1,101,"North","Laptop",1,1200,800),
new Order(2,102,"South","Mouse",2,25,10),
new Order(3,103,"East","Keyboard",1,75,40),
new Order(4,101,"North","Monitor",1,300,180),
new Order(5,104,"West","Laptop",1,1100,760),
new Order(6,102,"South","Keyboard",2,70,35),
new Order(7,105,"East","Mouse",3,24,9),
new Order(8,103,"East","Monitor",1,320,190),
new Order(9,106,"West","Laptop",1,1150,790),
new Order(10,101,"North","Mouse",4,22,8),
new Order(11,104,"West","Monitor",1,310,185),
new Order(12,105,"East","Laptop",1,1250,820),
new Order(13,106,"West","Keyboard",1,80,42),
new Order(14,102,"South","Monitor",1,290,175)
 );
 public static void main(String[]args){try{Set<Integer>ids=new HashSet<>();for(Order o:DATA)if(o.id()<=0||!ids.add(o.id())||o.qty()<=0||o.price()<0||o.cost()<0)throw new IllegalArgumentException("Invalid order");System.out.println("Day 116: Database Backup and Recovery\n"+SQL);double total=DATA.stream().mapToDouble(o->o.qty()*o.price()).sum();System.out.println("Backup manifest: rows="+DATA.size()+", revenue_control_total="+total);System.out.println("Restore verification is mandatory.");}catch(RuntimeException e){System.err.println("Execution failed: "+e.getMessage());System.exit(1);}}
}