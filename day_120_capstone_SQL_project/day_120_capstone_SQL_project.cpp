/* Day 120: Capstone SQL Project. Compile with g++ -std=c++17 -O2. */
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Order{int id,customer;string date,region,product;int qty;double price,cost;};
const string SQL="WITH daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY order_date), customer AS (SELECT customer_id,COUNT(*) AS order_count,SUM(quantity*unit_price) AS lifetime_revenue FROM orders GROUP BY customer_id), region AS (SELECT region,SUM(quantity*unit_price) AS revenue,SUM(quantity*(unit_price-unit_cost)) AS gross_profit FROM orders GROUP BY region), product AS (SELECT product,SUM(quantity) AS units_sold,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY product) SELECT 'daily' AS report_type,order_date::TEXT AS dimension,ROUND(revenue,2) AS metric_one,ROUND(gross_profit,2) AS metric_two FROM daily UNION ALL SELECT 'customer',customer_id::TEXT,order_count,ROUND(lifetime_revenue,2) FROM customer UNION ALL SELECT 'region',region,ROUND(revenue,2),ROUND(gross_profit,2) FROM region UNION ALL SELECT 'product',product,units_sold,ROUND(revenue,2) FROM product ORDER BY report_type,dimension;";
vector<Order> orders={
{1,101,"2026-01-01","North","Laptop",1,1200,800},{2,102,"2026-01-01","South","Mouse",2,25,10},{3,103,"2026-01-02","East","Keyboard",1,75,40},{4,101,"2026-01-03","North","Monitor",1,300,180},{5,104,"2026-01-04","West","Laptop",1,1100,760},{6,102,"2026-01-05","South","Keyboard",2,70,35},{7,105,"2026-01-06","East","Mouse",3,24,9},{8,103,"2026-01-07","East","Monitor",1,320,190},{9,106,"2026-01-08","West","Laptop",1,1150,790},{10,101,"2026-01-09","North","Mouse",4,22,8},{11,104,"2026-01-10","West","Monitor",1,310,185},{12,105,"2026-01-12","East","Laptop",1,1250,820},{13,106,"2026-01-13","West","Keyboard",1,80,42},{14,102,"2026-01-15","South","Monitor",1,290,175}
};
int main(){try{set<int>ids;for(const auto&o:orders)if(o.id<=0||!ids.insert(o.id).second||o.qty<=0||o.price<0||o.cost<0)throw runtime_error("Invalid record");cout<<"Day 120: Capstone SQL Project\\n"<<SQL<<"\\n";double revenue=0,profit=0;set<int>customers;map<string,double>regions;for(const auto&o:orders){revenue+=o.qty*o.price;profit+=o.qty*(o.price-o.cost);customers.insert(o.customer);regions[o.region]+=o.qty*o.price;}cout<<"Orders="<<orders.size()<<" customers="<<customers.size()<<" revenue="<<revenue<<" gross_profit="<<profit<<" margin_pct="<<(100*profit/revenue)<<"\\n";for(const auto&[k,v]:regions)cout<<k<<" revenue="<<v<<"\\n";return 0;}catch(const exception&e){cerr<<e.what()<<"\\n";return 1;}}
