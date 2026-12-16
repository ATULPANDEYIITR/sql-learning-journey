import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/**
 * Analytical SQL concepts implemented in Java 17.
 * Cohort analysis, retention, conversion and segmentation.
 *
 * Run:
 * javac AnalyticalAnalytics.java
 * java AnalyticalAnalytics
 */
public class AnalyticalAnalytics {

    record User(
        int id,
        LocalDate signup,
        String country,
        String channel,
        String device
    ) {}

    record Event(
        int userId,
        String type,
        LocalDate date,
        double revenue
    ) {}

    static class UserMetrics {
        String country;
        String channel;
        String device;
        int purchases;
        int activities;
        double revenue;

        UserMetrics(User user) {
            country = user.country();
            channel = user.channel();
            device = user.device();
        }
    }

    static class ChannelMetrics {
        int users;
        int purchases;
        int activities;
        double revenue;
    }

    private final List<User> users = new ArrayList<>();
    private final List<Event> events = new ArrayList<>();
    private final Map<Integer, User> usersById = new HashMap<>();

    private void loadData() {
        addUser(1, "2026-01-01", "India", "Organic", "Mobile");
        addUser(2, "2026-01-01", "USA", "Paid", "Desktop");
        addUser(3, "2026-01-02", "India", "Referral", "Mobile");
        addUser(4, "2026-01-02", "UK", "Organic", "Desktop");
        addUser(5, "2026-01-03", "USA", "Paid", "Mobile");
        addUser(6, "2026-01-03", "India", "Organic", "Desktop");
        addUser(7, "2026-01-04", "UK", "Referral", "Mobile");
        addUser(8, "2026-01-04", "India", "Paid", "Mobile");

        addEvent(1, "signup", "2026-01-01", 0);
        addEvent(1, "active", "2026-01-01", 0);
        addEvent(1, "active", "2026-01-02", 0);
        addEvent(1, "purchase", "2026-01-03", 120);

        addEvent(2, "signup", "2026-01-01", 0);
        addEvent(2, "active", "2026-01-01", 0);
        addEvent(2, "purchase", "2026-01-02", 200);

        addEvent(3, "signup", "2026-01-02", 0);
        addEvent(3, "active", "2026-01-02", 0);
        addEvent(3, "active", "2026-01-03", 0);
        addEvent(3, "purchase", "2026-01-04", 80);

        addEvent(4, "signup", "2026-01-02", 0);
        addEvent(4, "active", "2026-01-03", 0);

        addEvent(5, "signup", "2026-01-03", 0);
        addEvent(5, "active", "2026-01-03", 0);
        addEvent(5, "purchase", "2026-01-05", 150);

        addEvent(6, "signup", "2026-01-03", 0);
        addEvent(6, "active", "2026-01-04", 0);

        addEvent(7, "signup", "2026-01-04", 0);
        addEvent(7, "active", "2026-01-04", 0);

        addEvent(8, "signup", "2026-01-04", 0);
        addEvent(8, "active", "2026-01-05", 0);
        addEvent(8, "purchase", "2026-01-06", 300);
    }

    private void addUser(
        int id,
        String signup,
        String country,
        String channel,
        String device
    ) {
        User user = new User(
            id, LocalDate.parse(signup), country, channel, device
        );
        users.add(user);
    }

    private void addEvent(
        int userId,
        String type,
        String date,
        double revenue
    ) {
        events.add(new Event(
            userId, type, LocalDate.parse(date), revenue
        ));
    }

    private void validateData() {
        usersById.clear();

        for (User user : users) {
            if (user.id() <= 0 ||
                user.country().isBlank() ||
                user.channel().isBlank() ||
                user.device().isBlank()) {
                throw new IllegalArgumentException("Invalid user data.");
            }

            if (usersById.putIfAbsent(user.id(), user) != null) {
                throw new IllegalArgumentException("Duplicate user ID.");
            }
        }

        for (Event event : events) {
            if (!usersById.containsKey(event.userId())) {
                throw new IllegalArgumentException(
                    "Event references unknown user."
                );
            }

            if (!Set.of("signup", "active", "purchase").contains(event.type())) {
                throw new IllegalArgumentException("Invalid event type.");
            }

            if (event.revenue() < 0 ||
                !Double.isFinite(event.revenue())) {
                throw new IllegalArgumentException("Invalid revenue.");
            }
        }
    }

    private static double percentage(long numerator, long denominator) {
        if (denominator == 0) return 0;
        return Math.round(10000.0 * numerator / denominator) / 100.0;
    }

    private static void header(String title) {
        System.out.println("\n" + "=".repeat(75));
        System.out.println(title);
        System.out.println("=".repeat(75));
    }

    private void cohortAnalysis() {
        Map<YearMonth, Integer> cohortSizes = new TreeMap<>();
        Map<YearMonth, Map<Long, Set<Integer>>> retained = new TreeMap<>();

        for (User user : users) {
            YearMonth cohort = YearMonth.from(user.signup());
            cohortSizes.merge(cohort, 1, Integer::sum);
        }

        for (Event event : events) {
            if (!event.type().equals("active")) continue;

            YearMonth cohort = YearMonth.from(
                usersById.get(event.userId()).signup()
            );

            YearMonth activity = YearMonth.from(event.date());

            if (activity.isBefore(cohort)) continue;

            long period = ChronoUnit.MONTHS.between(cohort, activity);

            retained.computeIfAbsent(cohort, key -> new TreeMap<>())
                .computeIfAbsent(period, key -> new HashSet<>())
                .add(event.userId());
        }

        header("MONTHLY COHORT ANALYSIS");

        System.out.printf(
            "%-15s %-12s %-15s %-18s %s%n",
            "Cohort", "Period", "Cohort Size", "Retained", "Retention (%)"
        );

        retained.forEach((cohort, periods) -> {
            periods.forEach((period, ids) -> {
                int size = cohortSizes.get(cohort);

                System.out.printf(
                    "%-15s %-12d %-15d %-18d %.2f%%%n",
                    cohort, period, size, ids.size(),
                    percentage(ids.size(), size)
                );
            });
        });
    }

    private void dailyRetention() {
        Map<Integer, LocalDate> firstActivity = new HashMap<>();
        Map<LocalDate, Integer> cohortSizes = new TreeMap<>();

        Map<LocalDate, Map<Long, Set<Integer>>> retained = new TreeMap<>();

        for (Event event : events) {
            if (!event.type().equals("active")) continue;

            firstActivity.merge(
                event.userId(),
                event.date(),
                (oldDate, newDate) ->
                    oldDate.isBefore(newDate) ? oldDate : newDate
            );
        }

        firstActivity.values().forEach(date ->
            cohortSizes.merge(date, 1, Integer::sum)
        );

        for (Event event : events) {
            if (!event.type().equals("active")) continue;

            LocalDate first = firstActivity.get(event.userId());
            long day = ChronoUnit.DAYS.between(first, event.date());

            if (day < 0) continue;

            retained.computeIfAbsent(first, key -> new TreeMap<>())
                .computeIfAbsent(day, key -> new HashSet<>())
                .add(event.userId());
        }

        header("DAILY RETENTION ANALYSIS");

        retained.forEach((cohort, periods) -> {
            periods.forEach((day, ids) -> {
                System.out.printf(
                    "%s | Day %d | Active: %d | Retention: %.2f%%%n",
                    cohort, day, ids.size(),
                    percentage(ids.size(), cohortSizes.get(cohort))
                );
            });
        });
    }

    private void conversionAnalysis() {
        Map<Integer, Set<String>> funnel = new HashMap<>();

        for (User user : users) {
            funnel.put(user.id(), new HashSet<>());
        }

        for (Event event : events) {
            funnel.get(event.userId()).add(event.type());
        }

        long signups = 0;
        long activated = 0;
        long purchased = 0;

        for (Set<String> values : funnel.values()) {
            if (values.contains("signup")) signups++;
            if (values.contains("active")) activated++;
            if (values.contains("purchase")) purchased++;
        }

        header("CONVERSION FUNNEL");

        System.out.println("Total users: " + users.size());
        System.out.println("Signups: " + signups);
        System.out.println("Activated users: " + activated);
        System.out.println("Purchasing users: " + purchased);

        System.out.printf(
            "Signup to activation: %.2f%%%n",
            percentage(activated, signups)
        );

        System.out.printf(
            "Signup to purchase: %.2f%%%n",
            percentage(purchased, signups)
        );

        System.out.printf(
            "Activation to purchase: %.2f%%%n",
            percentage(purchased, activated)
        );
    }

    private void segmentationAnalysis() {
        Map<Integer, UserMetrics> metrics = new TreeMap<>();

        for (User user : users) {
            metrics.put(user.id(), new UserMetrics(user));
        }

        for (Event event : events) {
            UserMetrics item = metrics.get(event.userId());

            if (event.type().equals("active")) {
                item.activities++;
            }

            if (event.type().equals("purchase")) {
                item.purchases++;
                item.revenue += event.revenue();
            }
        }

        Map<String, ChannelMetrics> channels = new HashMap<>();

        for (UserMetrics item : metrics.values()) {
            ChannelMetrics group = channels.computeIfAbsent(
                item.channel, key -> new ChannelMetrics()
            );

            group.users++;
            group.purchases += item.purchases;
            group.activities += item.activities;
            group.revenue += item.revenue;
        }

        header("ACQUISITION CHANNEL SEGMENTATION");

        channels.entrySet().stream()
            .sorted(Map.Entry.<String, ChannelMetrics>comparingByValue(
                Comparator.comparingDouble(
                    (ChannelMetrics value) -> value.revenue
                ).reversed()
            ))
            .forEach(entry -> {
                ChannelMetrics value = entry.getValue();

                System.out.printf(
                    "%s | Users: %d | Purchases: %d | Revenue: %.2f"
                    + " | Revenue/User: %.2f | Average Activities: %.2f%n",
                    entry.getKey(),
                    value.users,
                    value.purchases,
                    value.revenue,
                    value.revenue / value.users,
                    (double) value.activities / value.users
                );
            });

        header("USER VALUE SEGMENTATION");

        for (Map.Entry<Integer, UserMetrics> entry : metrics.entrySet()) {
            UserMetrics item = entry.getValue();

            String segment = item.revenue >= 200
                ? "High Value"
                : item.revenue >= 100
                    ? "Medium Value"
                    : "Low Value";

            System.out.printf(
                "User %d | %s | %s | Revenue: %.2f | %s%n",
                entry.getKey(),
                item.country,
                item.device,
                item.revenue,
                segment
            );
        }
    }

    public static void main(String[] args) {
        try {
            AnalyticalAnalytics application = new AnalyticalAnalytics();

            application.loadData();
            application.validateData();

            application.cohortAnalysis();
            application.dailyRetention();
            application.conversionAnalysis();
            application.segmentationAnalysis();

            System.out.println(
                "\nAll analytical reports completed successfully."
            );

        } catch (RuntimeException error) {
            System.err.println("Analytics error: " + error.getMessage());
            System.exit(1);
        }
    }
}
