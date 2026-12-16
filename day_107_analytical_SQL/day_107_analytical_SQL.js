"use strict";

/**
 * Analytical SQL concepts implemented with JavaScript.
 * Cohort analysis, retention, conversion rates and segmentation.
 *
 * Run: node analytics.js
 */

const users = [
    { id: 1, signup: "2026-01-01", country: "India", channel: "Organic", device: "Mobile" },
    { id: 2, signup: "2026-01-01", country: "USA", channel: "Paid", device: "Desktop" },
    { id: 3, signup: "2026-01-02", country: "India", channel: "Referral", device: "Mobile" },
    { id: 4, signup: "2026-01-02", country: "UK", channel: "Organic", device: "Desktop" },
    { id: 5, signup: "2026-01-03", country: "USA", channel: "Paid", device: "Mobile" },
    { id: 6, signup: "2026-01-03", country: "India", channel: "Organic", device: "Desktop" },
    { id: 7, signup: "2026-01-04", country: "UK", channel: "Referral", device: "Mobile" },
    { id: 8, signup: "2026-01-04", country: "India", channel: "Paid", device: "Mobile" }
];

const events = [
    [1, "signup", "2026-01-01", 0],
    [1, "active", "2026-01-01", 0],
    [1, "active", "2026-01-02", 0],
    [1, "purchase", "2026-01-03", 120],
    [2, "signup", "2026-01-01", 0],
    [2, "active", "2026-01-01", 0],
    [2, "purchase", "2026-01-02", 200],
    [3, "signup", "2026-01-02", 0],
    [3, "active", "2026-01-02", 0],
    [3, "active", "2026-01-03", 0],
    [3, "purchase", "2026-01-04", 80],
    [4, "signup", "2026-01-02", 0],
    [4, "active", "2026-01-03", 0],
    [5, "signup", "2026-01-03", 0],
    [5, "active", "2026-01-03", 0],
    [5, "purchase", "2026-01-05", 150],
    [6, "signup", "2026-01-03", 0],
    [6, "active", "2026-01-04", 0],
    [7, "signup", "2026-01-04", 0],
    [7, "active", "2026-01-04", 0],
    [8, "signup", "2026-01-04", 0],
    [8, "active", "2026-01-05", 0],
    [8, "purchase", "2026-01-06", 300]
].map(([userId, type, date, revenue]) => ({
    userId,
    type,
    date,
    revenue
}));

function validateData(users, events) {
    if (!Array.isArray(users) || !Array.isArray(events)) {
        throw new TypeError("Users and events must be arrays.");
    }

    const userIds = new Set();

    for (const user of users) {
        if (!Number.isSafeInteger(user.id) || user.id <= 0) {
            throw new TypeError("Invalid user ID.");
        }

        if (userIds.has(user.id)) {
            throw new Error(`Duplicate user ID: ${user.id}`);
        }

        if (!isValidDate(user.signup)) {
            throw new Error(`Invalid signup date for user ${user.id}`);
        }

        if (![user.country, user.channel, user.device].every(
            value => typeof value === "string" && value.trim().length > 0
        )) {
            throw new Error(`Invalid user attributes for ${user.id}`);
        }

        userIds.add(user.id);
    }

    for (const event of events) {
        if (!userIds.has(event.userId)) {
            throw new Error(`Unknown user ID: ${event.userId}`);
        }

        if (!["signup", "active", "purchase"].includes(event.type)) {
            throw new Error(`Invalid event type: ${event.type}`);
        }

        if (!isValidDate(event.date)) {
            throw new Error(`Invalid event date: ${event.date}`);
        }

        if (!Number.isFinite(event.revenue) || event.revenue < 0) {
            throw new Error("Revenue must be a non-negative number.");
        }
    }
}

function isValidDate(value) {
    if (typeof value !== "string" ||
        !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
        return false;
    }

    const parsed = new Date(`${value}T00:00:00Z`);

    return !Number.isNaN(parsed.getTime()) &&
        parsed.toISOString().slice(0, 10) === value;
}

function monthOf(date) {
    return date.slice(0, 7);
}

function daysBetween(first, second) {
    const a = Date.parse(`${first}T00:00:00Z`);
    const b = Date.parse(`${second}T00:00:00Z`);
    return Math.floor((b - a) / 86400000);
}

function monthDifference(first, second) {
    const [y1, m1] = first.split("-").map(Number);
    const [y2, m2] = second.split("-").map(Number);
    return (y2 - y1) * 12 + m2 - m1;
}

function percentage(numerator, denominator) {
    return denominator === 0
        ? 0
        : Number((100 * numerator / denominator).toFixed(2));
}

function printReport(title, rows) {
    console.log(`\n${"=".repeat(75)}\n${title}\n${"=".repeat(75)}`);

    if (rows.length === 0) {
        console.log("No results.");
        return;
    }

    const headers = Object.keys(rows[0]);
    console.log(headers.join(" | "));

    for (const row of rows) {
        console.log(headers.map(key => String(row[key])).join(" | "));
    }
}

function cohortAnalysis(users, events) {
    const cohortSizes = new Map();
    const activity = new Map();

    for (const user of users) {
        const cohort = monthOf(user.signup);
        cohortSizes.set(cohort, (cohortSizes.get(cohort) || 0) + 1);
    }

    for (const event of events) {
        if (event.type !== "active") continue;

        const user = usersById.get(event.userId);
        const cohort = monthOf(user.signup);
        const activityMonth = monthOf(event.date);

        if (activityMonth < cohort) continue;

        const key = `${cohort}|${activityMonth}`;
        if (!activity.has(key)) activity.set(key, new Set());

        activity.get(key).add(event.userId);
    }

    const results = [];

    for (const [key, activeUsers] of activity) {
        const [cohort, activityMonth] = key.split("|");
        const size = cohortSizes.get(cohort);

        results.push({
            cohort,
            period: monthDifference(cohort, activityMonth),
            cohortSize: size,
            retainedUsers: activeUsers.size,
            retention: percentage(activeUsers.size, size)
        });
    }

    results.sort((a, b) =>
        a.cohort.localeCompare(b.cohort) || a.period - b.period
    );

    return results;
}

function dailyRetention(users, events) {
    const firstActivity = new Map();
    const activity = new Map();

    for (const event of events) {
        if (event.type !== "active") continue;

        const current = firstActivity.get(event.userId);

        if (!current || event.date < current) {
            firstActivity.set(event.userId, event.date);
        }

        const key = `${event.userId}|${event.date}`;
        activity.set(key, { userId: event.userId, date: event.date });
    }

    const cohortSizes = new Map();
    const retained = new Map();

    for (const firstDate of firstActivity.values()) {
        cohortSizes.set(firstDate, (cohortSizes.get(firstDate) || 0) + 1);
    }

    for (const item of activity.values()) {
        const firstDate = firstActivity.get(item.userId);
        const day = daysBetween(firstDate, item.date);

        if (day < 0) continue;

        const key = `${firstDate}|${day}`;

        if (!retained.has(key)) retained.set(key, new Set());
        retained.get(key).add(item.userId);
    }

    return [...retained.entries()]
        .map(([key, ids]) => {
            const [cohortDate, day] = key.split("|");
            return {
                cohortDate,
                day: Number(day),
                activeUsers: ids.size,
                retention: percentage(ids.size, cohortSizes.get(cohortDate))
            };
        })
        .sort((a, b) =>
            a.cohortDate.localeCompare(b.cohortDate) || a.day - b.day
        );
}

function conversionAnalysis(users, events) {
    const funnel = new Map();

    for (const user of users) {
        funnel.set(user.id, {
            signup: false,
            active: false,
            purchase: false
        });
    }

    for (const event of events) {
        funnel.get(event.userId)[event.type] = true;
    }

    let signups = 0;
    let activated = 0;
    let purchased = 0;

    for (const metrics of funnel.values()) {
        if (metrics.signup) signups++;
        if (metrics.active) activated++;
        if (metrics.purchase) purchased++;
    }

    return [{
        totalUsers: users.length,
        signups,
        activated,
        purchased,
        signupToActivation: percentage(activated, signups),
        signupToPurchase: percentage(purchased, signups),
        activationToPurchase: percentage(purchased, activated)
    }];
}

function segmentationAnalysis(users, events) {
    const metrics = new Map();

    for (const user of users) {
        metrics.set(user.id, {
            channel: user.channel,
            country: user.country,
            device: user.device,
            purchases: 0,
            activities: 0,
            revenue: 0
        });
    }

    for (const event of events) {
        const item = metrics.get(event.userId);

        if (event.type === "active") item.activities++;
        if (event.type === "purchase") {
            item.purchases++;
            item.revenue += event.revenue;
        }
    }

    const groups = new Map();

    for (const item of metrics.values()) {
        if (!groups.has(item.channel)) {
            groups.set(item.channel, {
                channel: item.channel,
                users: 0,
                purchases: 0,
                revenue: 0,
                activities: 0
            });
        }

        const group = groups.get(item.channel);
        group.users++;
        group.purchases += item.purchases;
        group.revenue += item.revenue;
        group.activities += item.activities;
    }

    const channelResults = [...groups.values()]
        .map(group => ({
            ...group,
            revenuePerUser: Number((group.revenue / group.users).toFixed(2)),
            averageActivities: Number((group.activities / group.users).toFixed(2))
        }))
        .sort((a, b) => b.revenue - a.revenue);

    const userResults = [...metrics.entries()]
        .map(([userId, item]) => ({
            userId,
            country: item.country,
            device: item.device,
            revenue: item.revenue,
            segment: item.revenue >= 200
                ? "High Value"
                : item.revenue >= 100
                    ? "Medium Value"
                    : "Low Value"
        }))
        .sort((a, b) => b.revenue - a.revenue || a.userId - b.userId);

    return { channelResults, userResults };
}

const usersById = new Map(users.map(user => [user.id, user]));

function main() {
    validateData(users, events);

    printReport("MONTHLY COHORT ANALYSIS", cohortAnalysis(users, events));
    printReport("DAILY RETENTION ANALYSIS", dailyRetention(users, events));
    printReport("CONVERSION FUNNEL", conversionAnalysis(users, events));

    const segments = segmentationAnalysis(users, events);

    printReport("ACQUISITION CHANNEL SEGMENTATION", segments.channelResults);
    printReport("USER VALUE SEGMENTATION", segments.userResults);

    console.log("\nAll analytics completed successfully.");
}

try {
    main();
} catch (error) {
    console.error(`Analytics failed: ${error.message}`);
    process.exitCode = 1;
}
