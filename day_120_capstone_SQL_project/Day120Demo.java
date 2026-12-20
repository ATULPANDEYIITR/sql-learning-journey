import java.util.*;
/** Day 120: Capstone SQL Project. Compile: javac Day120Demo.java */
public class Day120Demo{
 record Order(int id,int customer,String date,String region,String product,int qty,double price,double cost){double revenue(){return qty*price;}double profit(){return qty*(price-cost);}}
 static final String SQL="WITH daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY order_date), customer AS (SELECT customer_id,COUNT(*) AS order_count,SUM(quantity*unit_price) AS lifetime_revenue FROM orders GROUP BY customer_id), region AS (SELECT region,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY region), product AS (SELECT product,SUM(quantity) AS units_sold,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY product) SELECT 'daily' AS report_type,order_date::TEXT AS dimension,ROUND(revenue,2) AS metric_one,ROUND(gross_profit,2) AS metric_two FROM daily UNION ALL SELECT 'customer',customer_id::TEXT,order_count,ROUND(lifetime_revenue,2) FROM customer UNION ALL SELECT 'region',region,ROUND(revenue,2),ROUND(gross_profit,2) FROM region UNION ALL SELECT 'product',product,units_sold,ROUND(revenue,2) FROM product ORDER BY report_type,dimension;";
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
 public static void main(String[]args){try{Set<Integer>ids=new HashSet<>();for(Order o:DATA)if(o.id()<=0||!ids.add(o.id())||o.qty()<=0||o.price()<0||o.cost()<0)throw new IllegalArgumentException("Invalid order");System.out.println("Day 120: Capstone SQL Project\n"+SQL);double revenue=DATA.stream().mapToDouble(Order::revenue).sum(),profit=DATA.stream().mapToDouble(Order::profit).sum();long customers=DATA.stream().map(Order::customer).distinct().count();System.out.printf("orders=%d customers=%d revenue=%.2f gross_profit=%.2f margin_pct=%.2f%n",DATA.size(),customers,revenue,profit,100*profit/revenue);}catch(RuntimeException e){System.err.println("Execution failed: "+e.getMessage());System.exit(1);}}
}