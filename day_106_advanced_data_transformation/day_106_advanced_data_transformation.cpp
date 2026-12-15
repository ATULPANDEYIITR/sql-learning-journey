#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_set>
#include <vector>

using namespace std;

struct Employee {
    int id;
    string name;
    double salary;
    vector<string> skills;
};

struct Department {
    string name;
    vector<Employee> employees;
    vector<string> employeeNames;
    vector<string> skills;
    double totalSalary = 0.0;
    double averageSalary = 0.0;
};

string trim(const string& value) {
    const size_t start = value.find_first_not_of(" \t\n\r");

    if (start == string::npos) {
        return "";
    }

    const size_t end = value.find_last_not_of(" \t\n\r");

    return value.substr(start, end - start + 1);
}

vector<Department> transformRecords(
    const map<string, vector<Employee>>& input
) {
    map<string, Department> grouped;
    unordered_set<int> seenIds;

    for (const auto& [departmentName, employees] : input) {
        string department = trim(departmentName);

        if (department.empty()) {
            throw invalid_argument("Department cannot be empty.");
        }

        for (const Employee& employee : employees) {
            if (employee.id < 0) {
                throw invalid_argument("Invalid employee ID.");
            }

            if (!seenIds.insert(employee.id).second) {
                throw invalid_argument("Duplicate employee ID.");
            }

            if (trim(employee.name).empty()) {
                throw invalid_argument("Employee name cannot be empty.");
            }

            if (!isfinite(employee.salary) || employee.salary < 0) {
                throw invalid_argument("Invalid salary.");
            }

            Department& group = grouped[department];
            group.name = department;

            Employee normalized = employee;
            normalized.name = trim(employee.name);

            set<string> uniqueSkills;

            for (const string& skill : employee.skills) {
                string cleaned = trim(skill);

                if (cleaned.empty()) {
                    throw invalid_argument("Empty skill detected.");
                }

                uniqueSkills.insert(cleaned);
            }

            normalized.skills.assign(
                uniqueSkills.begin(),
                uniqueSkills.end()
            );

            group.employees.push_back(normalized);
        }
    }

    vector<Department> result;

    for (auto& [name, department] : grouped) {
        auto& employees = department.employees;

        sort(
            employees.begin(),
            employees.end(),
            [](const Employee& a, const Employee& b) {
                if (a.salary != b.salary) {
                    return a.salary < b.salary;
                }

                return a.name < b.name;
            }
        );

        set<string> allSkills;

        for (const Employee& employee : employees) {
            department.employeeNames.push_back(employee.name);
            department.totalSalary += employee.salary;

            allSkills.insert(
                employee.skills.begin(),
                employee.skills.end()
            );
        }

        department.skills.assign(
            allSkills.begin(),
            allSkills.end()
        );

        if (!employees.empty()) {
            department.averageSalary =
                department.totalSalary / employees.size();
        }

        result.push_back(department);
    }

    return result;
}

void printJsonString(const string& value) {
    cout << '"';

    for (unsigned char character : value) {
        switch (character) {
            case '"': cout << "\\\""; break;
            case '\\': cout << "\\\\"; break;
            case '\n': cout << "\\n"; break;
            case '\r': cout << "\\r"; break;
            case '\t': cout << "\\t"; break;
            default:
                if (character < 32) {
                    cout << "\\u"
                         << hex << setw(4) << setfill('0')
                         << static_cast<int>(character)
                         << dec << setfill(' ');
                } else {
                    cout << character;
                }
        }
    }

    cout << '"';
}

void printStringArray(const vector<string>& values) {
    cout << "[";

    for (size_t i = 0; i < values.size(); ++i) {
        if (i > 0) cout << ", ";

        printJsonString(values[i]);
    }

    cout << "]";
}

void printResult(const vector<Department>& departments) {
    size_t totalEmployees = 0;

    for (const auto& department : departments) {
        totalEmployees += department.employees.size();
    }

    cout << fixed << setprecision(2);

    cout << "{\n";
    cout << "  \"department_count\": " << departments.size() << ",\n";
    cout << "  \"total_employees\": " << totalEmployees << ",\n";
    cout << "  \"departments\": [\n";

    for (size_t i = 0; i < departments.size(); ++i) {
        const auto& department = departments[i];

        cout << "    {\n";
        cout << "      \"department\": ";
        printJsonString(department.name);
        cout << ",\n";

        cout << "      \"employee_count\": "
             << department.employees.size() << ",\n";

        cout << "      \"employees\": [";

        for (size_t j = 0; j < department.employees.size(); ++j) {
            const auto& employee = department.employees[j];

            if (j > 0) cout << ", ";

            cout << "{\"id\": " << employee.id
                 << ", \"employee\": ";

            printJsonString(employee.name);

            cout << ", \"salary\": " << employee.salary
                 << ", \"skills\": ";

            printStringArray(employee.skills);

            cout << "}";
        }

        cout << "],\n";

        cout << "      \"employee_names\": ";
        printStringArray(department.employeeNames);
        cout << ",\n";

        cout << "      \"skills\": ";
        printStringArray(department.skills);
        cout << ",\n";

        cout << "      \"average_salary\": "
             << department.averageSalary << ",\n";

        cout << "      \"total_salary\": "
             << department.totalSalary << "\n";

        cout << "    }";

        if (i + 1 < departments.size()) cout << ",";

        cout << "\n";
    }

    cout << "  ]\n";
    cout << "}\n";
}

int main() {
    try {
        map<string, vector<Employee>> records = {
            {
                "Engineering",
                {
                    {1, "Alice", 90000, {"Python", "SQL", "Docker"}},
                    {2, "Bob", 85000, {"JavaScript", "SQL"}}
                }
            },
            {
                "Security",
                {
                    {3, "Charlie", 95000, {"Python", "Cryptography"}},
                    {4, "David", 88000, {"Linux", "Python"}}
                }
            }
        };

        vector<Department> result = transformRecords(records);

        printResult(result);

    } catch (const exception& error) {
        cerr << "Transformation error: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}
