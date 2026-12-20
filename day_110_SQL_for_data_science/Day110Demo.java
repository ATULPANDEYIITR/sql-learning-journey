import java.time.LocalDate;
import java.util.*;

/** Day 110: SQL for Data Science. Compile with javac Day110Demo.java; run java Day110Demo. */
public class Day110Demo {
 record Order(int id,int customer,String date,String region,String product,int quantity,double price,double cost){
  double revenue(){return quantity*price;} double profit(){return quantity*(price-cost);}
 }
 static final String SQL="WITH features AS (SELECT customer_id, COUNT(*) AS frequency, SUM(quantity * unit_price) AS monetary_value, AVG(quantity * unit_price) AS average_order_value, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, frequency, ROUND(monetary_value,2) AS monetary_value, ROUND(average_order_value,2) AS average_order_value, ROUND(gross_profit,2) AS gross_profit, recency_days, CASE WHEN frequency >= 3 THEN 1 ELSE 0 END AS frequent_customer FROM features ORDER BY customer_id;";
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
  try{validate();System.out.println("Day 110: SQL for Data Science\nPostgreSQL SQL pattern:\n"+SQL);
Map<Integer,List<Order>> groups=new TreeMap<>();for(Order o:DATA)groups.computeIfAbsent(o.customer(),k->new ArrayList<>()).add(o);for(var e:groups.entrySet()){double total=e.getValue().stream().mapToDouble(Order::revenue).sum();double gp=e.getValue().stream().mapToDouble(Order::profit).sum();System.out.printf("%d | frequency=%d | monetary=%.2f | AOV=%.2f | profit=%.2f%n",e.getKey(),e.getValue().size(),total,total/e.getValue().size(),gp);}
  }catch(RuntimeException error){System.err.println("Execution failed: "+error.getMessage());System.exit(1);}
 }
}
