#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <tuple>
#include <unordered_map>
#include <vector>

using namespace std;

struct User {
    int id;
    string signup;
    string country;
    string channel;
    string device;
};

struct Event {
    int userId;
    string type;
    string date;
    double revenue;
};

struct UserMetrics {
    string channel;
    string country;
    string device;
    int purchases = 0;
    int activities = 0;
    double revenue = 0.0;
};

struct ChannelMetrics {
    int users = 0;
    int purchases = 0;
    int activities = 0;
    double revenue = 0.0;
};

bool validDate(const string& value) {
    if (value.size() != 10 || value[4] != '-' || value[7] != '-') {
        return false;
    }

    for (size_t i = 0; i < value.size(); ++i) {
        if (i == 4 || i == 7) continue;
        if (!isdigit(static_cast<unsigned char>(value[i]))) return false;
    }

    int year = stoi(value.substr(0, 4));
    int month = stoi(value.substr(5, 2));
    int day = stoi(value.substr(8, 2));

    if (year < 1 || month < 1 || month > 12) return false;

    const vector<int> days = {
        31, 28, 31, 30, 31, 30,
        31, 31, 30, 31, 30, 31
    };

    int maximum = days[month - 1];

    bool leap = (year % 400 == 0) ||
                (year % 4 == 0 && year % 100 != 0);

    if (month == 2 && leap) maximum = 29;

    return day >= 1 && day <= maximum;
}

string monthOf(const string& date) {
    return date.substr(0, 7);
}

int monthDifference(const string& first, const string& second) {
    int y1 = stoi(first.substr(0, 4));
    int m1 = stoi(first.substr(5, 2));
    int y2 = stoi(second.substr(0, 4));
    int m2 = stoi(second.substr(5, 2));

    return (y2 - y1) * 12 + m2 - m1;
}

long long serialDay(const string& date) {
    int year = stoi(date.substr(0, 4));
    unsigned month = stoi(date.substr(5, 2));
    unsigned day = stoi(date.substr(8, 2));

    year -= month <= 2;

    const int era = (year >= 0 ? year : year - 399) / 400;
    const unsigned yearOfEra = static_cast<unsigned>(year - era * 400);

    const unsigned dayOfYear =
        (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1;

    const unsigned dayOfEra =
        yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear;

    return static_cast<long long>(era) * 146097 +
           static_cast<long long>(dayOfEra);
}

double percentage(int numerator, int denominator) {
    if (denominator == 0) return 0.0;
    return round(10000.0 * numerator / denominator) / 100.0;
}

void validateData(
    const vector<User>& users,
    const vector<Event>& events
) {
    set<int> ids;

    for (const auto& user : users) {
        if (user.id <= 0 || !ids.insert(user.id).second) {
            throw runtime_error("Invalid or duplicate user ID.");
        }

        if (!validDate(user.signup) ||
            user.country.empty() ||
            user.channel.empty() ||
            user.device.empty()) {
            throw runtime_error("Invalid user data.");
        }
    }

    for (const auto& event : events) {
        if (!ids.count(event.userId)) {
            throw runtime_error("Event references an unknown user.");
        }

        if (!validDate(event.date)) {
            throw runtime_error("Invalid event date.");
        }

        if (event.type != "signup" &&
            event.type != "active" &&
            event.type != "purchase") {
            throw runtime_error("Invalid event type.");
        }

        if (!isfinite(event.revenue) || event.revenue < 0) {
            throw runtime_error("Invalid event revenue.");
        }
    }
}

void printHeader(const string& title) {
    cout << "\n" << string(75, '=') << "\n";
    cout << title << "\n";
    cout << string(75, '=') << "\n";
}

void cohortAnalysis(
    const vector<User>& users,
    const vector<Event>& events
) {
    map<int, string> signup;
    map<string, int> sizes;
    map<pair<string, int>, set<int>> retained;

    for (const auto& user : users) {
        signup[user.id] = monthOf(user.signup);
        sizes[signup[user.id]]++;
    }

    for (const auto& event : events) {
        if (event.type != "active") continue;

        string cohort = signup.at(event.userId);
        string activityMonth = monthOf(event.date);

        if (activityMonth < cohort) continue;

        int period = monthDifference(cohort, activityMonth);
        retained[{cohort, period}].insert(event.userId);
    }

    printHeader("MONTHLY COHORT ANALYSIS");

    cout << left
         << setw(15) << "Cohort"
         << setw(12) << "Period"
         << setw(15) << "Cohort Size"
         << setw(18) << "Retained"
         << "Retention (%)\n";

    for (const auto& [key, ids] : retained) {
        const auto& [cohort, period] = key;
        int size = sizes.at(cohort);

        cout << left
             << setw(15) << cohort
             << setw(12) << period
             << setw(15) << size
             << setw(18) << ids.size()
             << fixed << setprecision(2)
             << percentage(static_cast<int>(ids.size()), size)
             << "\n";
    }
}

void dailyRetention(
    const vector<User>& users,
    const vector<Event>& events
) {
    map<int, string> first;
    map<string, int> cohortSizes;
    map<pair<string, int>, set<int>> retained;

    for (const auto& event : events) {
        if (event.type != "active") continue;

        if (!first.count(event.userId) ||
            event.date < first[event.userId]) {
            first[event.userId] = event.date;
        }
    }

    for (const auto& [id, date] : first) {
        cohortSizes[date]++;
    }

    for (const auto& event : events) {
        if (event.type != "active") continue;

        if (!first.count(event.userId)) continue;

        const string& cohort = first.at(event.userId);
        int day = static_cast<int>(
            serialDay(event.date) - serialDay(cohort)
        );

        if (day >= 0) retained[{cohort, day}].insert(event.userId);
    }

    printHeader("DAILY RETENTION ANALYSIS");

    cout << left
         << setw(15) << "Cohort Date"
         << setw(12) << "Day"
         << setw(15) << "Active Users"
         << "Retention (%)\n";

    for (const auto& [key, ids] : retained) {
        const auto& [cohort, day] = key;

        cout << left
             << setw(15) << cohort
             << setw(12) << day
             << setw(15) << ids.size()
             << fixed << setprecision(2)
             << percentage(
                 static_cast<int>(ids.size()),
                 cohortSizes.at(cohort)
             )
             << "\n";
    }
}

void conversionAnalysis(
    const vector<User>& users,
    const vector<Event>& events
) {
    map<int, array<bool, 3>> funnel;

    for (const auto& user : users) {
        funnel[user.id] = {false, false, false};
    }

    for (const auto& event : events) {
        int index = event.type == "signup" ? 0 :
                    event.type == "active" ? 1 : 2;

        funnel[event.userId][index] = true;
    }

    int signups = 0;
    int activated = 0;
    int purchased = 0;

    for (const auto& [id, values] : funnel) {
        signups += values[0];
        activated += values[1];
        purchased += values[2];
    }

    printHeader("CONVERSION FUNNEL");

    cout << "Total users: " << users.size() << "\n";
    cout << "Signups: " << signups << "\n";
    cout << "Activated users: " << activated << "\n";
    cout << "Purchasing users: " << purchased << "\n";

    cout << fixed << setprecision(2);
    cout << "Signup to activation: "
         << percentage(activated, signups) << "%\n";

    cout << "Signup to purchase: "
         << percentage(purchased, signups) << "%\n";

    cout << "Activation to purchase: "
         << percentage(purchased, activated) << "%\n";
}

void segmentationAnalysis(
    const vector<User>& users,
    const vector<Event>& events
) {
    map<int, UserMetrics> metrics;

    for (const auto& user : users) {
        metrics[user.id] = {
            user.channel,
            user.country,
            user.device
        };
    }

    for (const auto& event : events) {
        auto& item = metrics.at(event.userId);

        if (event.type == "active") item.activities++;

        if (event.type == "purchase") {
            item.purchases++;
            item.revenue += event.revenue;
        }
    }

    map<string, ChannelMetrics> channels;

    for (const auto& [id, item] : metrics) {
        auto& group = channels[item.channel];

        group.users++;
        group.purchases += item.purchases;
        group.activities += item.activities;
        group.revenue += item.revenue;
    }

    vector<pair<string, ChannelMetrics>> ordered(
        channels.begin(), channels.end()
    );

    sort(ordered.begin(), ordered.end(),
         [](const auto& a, const auto& b) {
             return a.second.revenue > b.second.revenue;
         });

    printHeader("ACQUISITION CHANNEL SEGMENTATION");

    cout << fixed << setprecision(2);

    for (const auto& [channel, group] : ordered) {
        cout << channel
             << " | Users: " << group.users
             << " | Purchases: " << group.purchases
             << " | Revenue: " << group.revenue
             << " | Revenue/User: "
             << group.revenue / group.users
             << " | Average Activity: "
             << static_cast<double>(group.activities) / group.users
             << "\n";
    }

    printHeader("USER VALUE SEGMENTATION");

    for (const auto& [id, item] : metrics) {
        string segment = item.revenue >= 200 ? "High Value" :
                         item.revenue >= 100 ? "Medium Value" :
                                               "Low Value";

        cout << "User " << id
             << " | " << item.country
             << " | " << item.device
             << " | Revenue: " << item.revenue
             << " | " << segment << "\n";
    }
}

int main() {
    try {
        vector<User> users = {
            {1, "2026-01-01", "India", "Organic", "Mobile"},
            {2, "2026-01-01", "USA", "Paid", "Desktop"},
            {3, "2026-01-02", "India", "Referral", "Mobile"},
            {4, "2026-01-02", "UK", "Organic", "Desktop"},
            {5, "2026-01-03", "USA", "Paid", "Mobile"},
            {6, "2026-01-03", "India", "Organic", "Desktop"},
            {7, "2026-01-04", "UK", "Referral", "Mobile"},
            {8, "2026-01-04", "India", "Paid", "Mobile"}
        };

        vector<Event> events = {
            {1, "signup", "2026-01-01", 0},
            {1, "active", "2026-01-01", 0},
            {1, "active", "2026-01-02", 0},
            {1, "purchase", "2026-01-03", 120},
            {2, "signup", "2026-01-01", 0},
            {2, "active", "2026-01-01", 0},
            {2, "purchase", "2026-01-02", 200},
            {3, "signup", "2026-01-02", 0},
            {3, "active", "2026-01-02", 0},
            {3, "active", "2026-01-03", 0},
            {3, "purchase", "2026-01-04", 80},
            {4, "signup", "2026-01-02", 0},
            {4, "active", "2026-01-03", 0},
            {5, "signup", "2026-01-03", 0},
            {5, "active", "2026-01-03", 0},
            {5, "purchase", "2026-01-05", 150},
            {6, "signup", "2026-01-03", 0},
            {6, "active", "2026-01-04", 0},
            {7, "signup", "2026-01-04", 0},
            {7, "active", "2026-01-04", 0},
            {8, "signup", "2026-01-04", 0},
            {8, "active", "2026-01-05", 0},
            {8, "purchase", "2026-01-06", 300}
        };

        validateData(users, events);

        cohortAnalysis(users, events);
        dailyRetention(users, events);
        conversionAnalysis(users, events);
        segmentationAnalysis(users, events);

        cout << "\nAll analytical reports completed successfully.\n";

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
