/* Day 118: Advanced Data Engineering SQL. Compile with g++ -std=c++17 -O2. */
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Order{int id,customer;string date,region,product;int qty;double price,cost;};
const string SQL="WITH ranked AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY order_id ORDER BY source_updated_at DESC,ingest_id DESC) AS version_no FROM staging_orders), latest AS (SELECT * FROM ranked WHERE version_no=1) INSERT INTO orders(order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost) SELECT order_id,customer_id,order_date,region,channel,product,quantity,unit_price,unit_cost FROM latest ON CONFLICT(order_id) DO UPDATE SET customer_id=EXCLUDED.customer_id,order_date=EXCLUDED.order_date,region=EXCLUDED.region,channel=EXCLUDED.channel,product=EXCLUDED.product,quantity=EXCLUDED.quantity,unit_price=EXCLUDED.unit_price,unit_cost=EXCLUDED.unit_cost;";
vector<Order> orders={
{1,101,"2026-01-01","North","Laptop",1,1200,800},{2,102,"2026-01-01","South","Mouse",2,25,10},{3,103,"2026-01-02","East","Keyboard",1,75,40},{4,101,"2026-01-03","North","Monitor",1,300,180},{5,104,"2026-01-04","West","Laptop",1,1100,760},{6,102,"2026-01-05","South","Keyboard",2,70,35},{7,105,"2026-01-06","East","Mouse",3,24,9},{8,103,"2026-01-07","East","Monitor",1,320,190},{9,106,"2026-01-08","West","Laptop",1,1150,790},{10,101,"2026-01-09","North","Mouse",4,22,8},{11,104,"2026-01-10","West","Monitor",1,310,185},{12,105,"2026-01-12","East","Laptop",1,1250,820},{13,106,"2026-01-13","West","Keyboard",1,80,42},{14,102,"2026-01-15","South","Monitor",1,290,175}
};
int main(){try{set<int>ids;for(const auto&o:orders)if(o.id<=0||!ids.insert(o.id).second||o.qty<=0||o.price<0||o.cost<0)throw runtime_error("Invalid record");cout<<"Day 118: Advanced Data Engineering SQL\\n"<<SQL<<"\\n";map<int,Order> latest;for(const auto&o:orders)latest[o.id]=o;cout<<"Input rows="<<orders.size()<<" unique keys="<<latest.size()<<"\\n";return 0;}catch(const exception&e){cerr<<e.what()<<"\\n";return 1;}}
