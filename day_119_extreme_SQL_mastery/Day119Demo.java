import java.util.*;
/** Day 119: Extreme SQL Mastery. Compile: javac Day119Demo.java */
public class Day119Demo{
 record Order(int id,int customer,String date,String region,String product,int qty,double price,double cost){double revenue(){return qty*price;}double profit(){return qty*(price-cost);}}
 static final String SQL="WITH RECURSIVE calendar(day) AS (SELECT MIN(order_date) FROM orders UNION ALL SELECT day+1 FROM calendar WHERE day < (SELECT MAX(order_date) FROM orders)), daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY order_date), filled AS (SELECT c.day,COALESCE(d.revenue,0) AS revenue FROM calendar c LEFT JOIN daily d ON d.order_date=c.day), analytics AS (SELECT day,revenue,AVG(revenue) OVER(ORDER BY day ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_three_days,LAG(revenue) OVER(ORDER BY day) AS previous_day,SUM(revenue) OVER(ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue FROM filled) SELECT day,revenue,ROUND(rolling_three_days,2) AS rolling_three_days,previous_day,ROUND(running_revenue,2) AS running_revenue,ROUND(100.0*(revenue-previous_day)/NULLIF(previous_day,0),2) AS change_pct FROM analytics ORDER BY day;";
 static final List<Order> DATA=List.of(
new Order(1,101,"2026-01-01","North","Laptop",1,1200,800),
new Order(2,102,"2026-01-01","South","Mouse",2,25,10),
new Order(3,103,"2026-01-02","East","Keyboard",1,75,40),
new Order(4,101,"2026-01-03","North","Monitor",1,300,180),
new Order(5,104,"2026-01-04","West","Laptop",1,1100,760),
new Order(6,102,"2026-01-05","South","Keyboard",2,70,35),
new Order(7,105,"2026-01-06","East","Mouse",3,24,9),
new Order(8,103,"2026-01-07","East","Monitor",1,320,190),
new Order(9,106,"2026-01-08","West","Laptop",1,1150,790),
new Order(10,101,"2026-01-09","North","Mouse",4,22,8),
new Order(11,104,"2026-01-10","West","Monitor",1,310,185),
new Order(12,105,"2026-01-12","East","Laptop",1,1250,820),
new Order(13,106,"2026-01-13","West","Keyboard",1,80,42),
new Order(14,102,"2026-01-15","South","Monitor",1,290,175)
 );
 public static void main(String[]args){try{Set<Integer>ids=new HashSet<>();for(Order o:DATA)if(o.id()<=0||!ids.add(o.id())||o.qty()<=0||o.price()<0||o.cost()<0)throw new IllegalArgumentException("Invalid order");System.out.println("Day 119: Extreme SQL Mastery\n"+SQL);Map<String,Double> daily=new TreeMap<>();for(Order o:DATA)daily.merge(o.date(),o.revenue(),Double::sum);double running=0;List<Double> frame=new ArrayList<>();for(var e:daily.entrySet()){running+=e.getValue();frame.add(e.getValue());if(frame.size()>3)frame.remove(0);double avg=frame.stream().mapToDouble(Double::doubleValue).average().orElse(0);System.out.printf("%s | revenue=%.2f | moving_avg=%.2f | running=%.2f%n",e.getKey(),e.getValue(),avg,running);}}catch(RuntimeException e){System.err.println("Execution failed: "+e.getMessage());System.exit(1);}}
}