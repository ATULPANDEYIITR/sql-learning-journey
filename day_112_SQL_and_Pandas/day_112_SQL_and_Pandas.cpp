/*
 * Day 112: SQL + Pandas
 * C++17 data validation and report demonstration.
 * Compile: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_SQL_and_Pandas.cpp -o demo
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
const string SQL="SELECT region, product, COUNT(*) AS order_count, SUM(quantity) AS units_sold, SUM(quantity * unit_price) AS revenue, SUM(quantity * (unit_price - unit_cost)) AS gross_profit FROM orders GROUP BY region, product ORDER BY revenue DESC;";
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
int main(){try{validate();cout<<"Day 112: SQL + Pandas\n\nPostgreSQL SQL pattern:\n"<<SQL<<"\n";
map<pair<string,string>,double> totals;for(const auto&o:data)totals[{o.region,o.product}]+=o.revenue();cout<<"Grouped DataFrame preview\n";for(const auto&[key,value]:totals)cout<<key.first<<" | "<<key.second<<" | revenue="<<value<<"\n";
return 0;}catch(const exception&e){cerr<<"Execution failed: "<<e.what()<<"\n";return 1;}}
