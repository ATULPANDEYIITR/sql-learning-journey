/*
 * Day 110: SQL for Data Science
 * C++17 data validation and report demonstration.
 * Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_SQL_for_data_science.cpp -o demo
 */
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Order{int id,customer;string date,region,product;int quantity;double price,cost;double revenue()const{return quantity*price;}double profit()const{return quantity*(price-cost);}};
const string SQL="WITH features AS (SELECT customer_id, COUNT(*) AS frequency, SUM(quantity * unit_price) AS monetary_value, AVG(quantity * unit_price) AS average_order_value, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, frequency, ROUND(monetary_value,2) AS monetary_value, ROUND(average_order_value,2) AS average_order_value, ROUND(gross_profit,2) AS gross_profit, recency_days, CASE WHEN frequency >= 3 THEN 1 ELSE 0 END AS frequent_customer FROM features ORDER BY customer_id;";
vector<Order> data={
 {1,101,"2026-01-01","North","Laptop",1,1200.0,800.0},
 {2,102,"2026-01-01","South","Mouse",2,25.0,10.0},
 {3,103,"2026-01-02","East","Keyboard",1,75.0,40.0},
 {4,101,"2026-01-03","North","Monitor",1,300.0,180.0},
 {5,104,"2026-01-04","West","Laptop",1,1100.0,760.0},
 {6,102,"2026-01-05","South","Keyboard",2,70.0,35.0},
 {7,105,"2026-01-06","East","Mouse",3,24.0,9.0},
 {8,103,"2026-01-07","East","Monitor",1,320.0,190.0},
 {9,106,"2026-01-08","West","Laptop",1,1150.0,790.0},
 {10,101,"2026-01-09","North","Mouse",4,22.0,8.0},
 {11,104,"2026-01-10","West","Monitor",1,310.0,185.0},
 {12,105,"2026-01-12","East","Laptop",1,1250.0,820.0},
 {13,106,"2026-01-13","West","Keyboard",1,80.0,42.0},
 {14,102,"2026-01-15","South","Monitor",1,290.0,175.0}
};
void validate(){set<int> ids;for(const auto&o:data){if(o.id<=0||!ids.insert(o.id).second||o.customer<=0||o.quantity<=0||o.price<0||o.cost<0||!isfinite(o.price)||!isfinite(o.cost))throw runtime_error("Invalid order record");}}
int main(){try{validate();cout<<"Day 110: SQL for Data Science\n\nPostgreSQL SQL pattern:\n"<<SQL<<"\n";
map<int,vector<Order>> groups;for(const auto&o:data)groups[o.customer].push_back(o);cout<<"Customer feature matrix\n";for(const auto&[id,items]:groups){double sum=0,gp=0;for(const auto&o:items){sum+=o.revenue();gp+=o.profit();}cout<<id<<" | frequency="<<items.size()<<" | monetary="<<fixed<<setprecision(2)<<sum<<" | AOV="<<sum/items.size()<<" | profit="<<gp<<"\n";}
return 0;}catch(const exception&e){cerr<<"Execution failed: "<<e.what()<<"\n";return 1;}}
