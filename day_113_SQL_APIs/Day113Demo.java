import java.time.LocalDate;
import java.util.*;

/** Day 113: SQL APIs. Compile with javac Day113Demo.java; run java Day113Demo. */
public class Day113Demo {
 record Order(int id,int customer,String date,String region,String product,int quantity,double price,double cost){
  double revenue(){return quantity*price;} double profit(){return quantity*(price-cost);}
 }
 static final String SQL="SELECT order_id, order_date, customer_id, region, product, quantity, quantity * unit_price AS revenue FROM orders WHERE region = $1 ORDER BY order_date DESC, order_id DESC LIMIT $2 OFFSET $3;";
 static final List<Order> DATA=List.of(
  new Order(1,101,"2026-01-01","North","Laptop",1,1200.0,800.0),
  new Order(2,102,"2026-01-01","South","Mouse",2,25.0,10.0),
  new Order(3,103,"2026-01-02","East","Keyboard",1,75.0,40.0),
  new Order(4,101,"2026-01-03","North","Monitor",1,300.0,180.0),
  new Order(5,104,"2026-01-04","West","Laptop",1,1100.0,760.0),
  new Order(6,102,"2026-01-05","South","Keyboard",2,70.0,35.0),
  new Order(7,105,"2026-01-06","East","Mouse",3,24.0,9.0),
  new Order(8,103,"2026-01-07","East","Monitor",1,320.0,190.0),
  new Order(9,106,"2026-01-08","West","Laptop",1,1150.0,790.0),
  new Order(10,101,"2026-01-09","North","Mouse",4,22.0,8.0),
  new Order(11,104,"2026-01-10","West","Monitor",1,310.0,185.0),
  new Order(12,105,"2026-01-12","East","Laptop",1,1250.0,820.0),
  new Order(13,106,"2026-01-13","West","Keyboard",1,80.0,42.0),
  new Order(14,102,"2026-01-15","South","Monitor",1,290.0,175.0)
 );
 static void validate(){Set<Integer> ids=new HashSet<>();for(Order o:DATA){if(o.id()<=0||!ids.add(o.id())||o.customer()<=0||o.quantity()<=0||o.price()<0||o.cost()<0||!Double.isFinite(o.price())||!Double.isFinite(o.cost()))throw new IllegalArgumentException("Invalid order record");LocalDate.parse(o.date());}}
 public static void main(String[] args){
  try{validate();System.out.println("Day 113: SQL APIs\nPostgreSQL SQL pattern:\n"+SQL);
int limit=5,offset=0;if(limit<1||limit>100||offset<0)throw new IllegalArgumentException("Invalid pagination");long count=DATA.stream().filter(o->o.region().equals("North")).count();System.out.println("API query validated: region=North, limit="+limit+", offset="+offset+", matching rows="+count);
  }catch(RuntimeException error){System.err.println("Execution failed: "+error.getMessage());System.exit(1);}
 }
}
