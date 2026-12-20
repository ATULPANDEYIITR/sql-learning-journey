import java.util.*;
/** Day 118: Advanced Data Engineering SQL. Compile: javac Day118Demo.java */
public class Day118Demo{
 record Order(int id,int customer,String date,String region,String product,int qty,double price,double cost){double revenue(){return qty*price;}double profit(){return qty*(price-cost);}}
 static final String SQL="WITH ranked AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY order_id ORDER BY source_updated_at DESC,ingest_id DESC) AS version_no FROM staging_orders), latest AS (SELECT * FROM ranked WHERE version_no=1) INSERT INTO orders(order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost) SELECT order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost FROM latest ON CONFLICT(order_id) DO UPDATE SET customer_id=EXCLUDED.customer_id,order_date=EXCLUDED.order_date,region=EXCLUDED.region,channel=EXCLUDED.channel,product=EXCLUDED.product,quantity=EXCLUDED.quantity,unit_price=EXCLUDED.unit_price,unit_cost=EXCLUDED.unit_cost;";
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
 public static void main(String[]args){try{Set<Integer>ids=new HashSet<>();for(Order o:DATA)if(o.id()<=0||!ids.add(o.id())||o.qty()<=0||o.price()<0||o.cost()<0)throw new IllegalArgumentException("Invalid order");System.out.println("Day 118: Advanced Data Engineering SQL\n"+SQL);Map<Integer,Order> unique=new LinkedHashMap<>();for(Order o:DATA)unique.put(o.id(),o);System.out.println("Input rows="+DATA.size()+" unique business keys="+unique.size());}catch(RuntimeException e){System.err.println("Execution failed: "+e.getMessage());System.exit(1);}}
}