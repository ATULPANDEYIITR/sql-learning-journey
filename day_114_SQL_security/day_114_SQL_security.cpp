/* Day 114: SQL Security. Compile: g++ -std=c++17 -O2 day_114_SQL_security.cpp -o demo */
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Order{int id,customer;string region,product;int qty;double price,cost;};
const string SQL=undefined;
vector<Order> orders={
{1,101,"North","Laptop",1,1200,800,{2,102,"South","Mouse",2,25,10,{3,103,"East","Keyboard",1,75,40,{4,101,"North","Monitor",1,300,180,{5,104,"West","Laptop",1,1100,760,{6,102,"South","Keyboard",2,70,35,{7,105,"East","Mouse",3,24,9,{8,103,"East","Monitor",1,320,190,{9,106,"West","Laptop",1,1150,790,{10,101,"North","Mouse",4,22,8,{11,104,"West","Monitor",1,310,185,{12,105,"East","Laptop",1,1250,820,{13,106,"West","Keyboard",1,80,42,{14,102,"South","Monitor",1,290,175
};
int main(){try{set<int> ids;for(const auto&o:orders){if(o.id<=0||!ids.insert(o.id).second||o.customer<=0||o.qty<=0||o.price<0||o.cost<0)throw runtime_error("Invalid data");}cout<<"Day 114: SQL Security\\n"<<SQL<<"\\n";map<string,set<string>> grants{{"report_reader",{"sales:read"}},{"etl_writer",{"sales:read","sales:write"}}};if(!grants["report_reader"].count("sales:read"))throw runtime_error("Permission denied");cout<<"Least-privilege reader check: PASS\\n";return 0;}catch(const exception&e){cerr<<e.what()<<"\\n";return 1;}}
