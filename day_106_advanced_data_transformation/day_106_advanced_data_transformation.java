import java.util.*;
import java.util.stream.Collectors;

public class AdvancedDataTransformation {

    static class Employee {
        final int id;
        final String name;
        final double salary;
        final List<String> skills;

        Employee(int id, String name, double salary, List<String> skills) {
            this.id = id;
            this.name = name;
            this.salary = salary;
            this.skills = new ArrayList<>(skills);
        }
    }

    static class Department {
        final String name;
        final List<Employee> employees;
        final List<String> employeeNames;
        final List<String> skills;
        final double totalSalary;
        final double averageSalary;

        Department(
            String name,
            List<Employee> employees,
            List<String> employeeNames,
            List<String> skills,
            double totalSalary,
            double averageSalary
        ) {
            this.name = name;
            this.employees = employees;
            this.employeeNames = employeeNames;
            this.skills = skills;
            this.totalSalary = totalSalary;
            this.averageSalary = averageSalary;
        }
    }

    static List<Department> transformRecords(List<Employee> records) {
        Objects.requireNonNull(records, "Records cannot be null.");

        Map<String, List<Employee>> grouped = new TreeMap<>();
        Set<Integer> seenIds = new HashSet<>();

        for (Employee employee : records) {
            if (employee == null) {
                throw new IllegalArgumentException(
                    "Employee cannot be null."
                );
            }

            if (employee.id < 0) {
                throw new IllegalArgumentException("Invalid employee ID.");
            }

            if (!seenIds.add(employee.id)) {
                throw new IllegalArgumentException(
                    "Duplicate employee ID: " + employee.id
                );
            }

            String name = employee.name == null
                ? ""
                : employee.name.trim();

            if (name.isEmpty()) {
                throw new IllegalArgumentException(
                    "Employee name cannot be empty."
                );
            }

            if (!Double.isFinite(employee.salary) || employee.salary < 0) {
                throw new IllegalArgumentException("Invalid salary.");
            }

            if (employee.skills == null) {
                throw new IllegalArgumentException("Skills cannot be null.");
            }

            String department = getDepartment(employee);

            Employee normalized = new Employee(
                employee.id,
                name,
                employee.salary,
                normalizeSkills(employee.skills)
            );

            grouped.computeIfAbsent(
                department,
                key -> new ArrayList<>()
            ).add(normalized);
        }

        List<Department> result = new ArrayList<>();

        for (Map.Entry<String, List<Employee>> entry : grouped.entrySet()) {
            List<Employee> employees = entry.getValue();

            employees.sort(
                Comparator.comparingDouble((Employee e) -> e.salary)
                    .thenComparing(e -> e.name)
            );

            List<String> employeeNames = employees.stream()
                .map(e -> e.name)
                .collect(Collectors.toList());

            List<String> skills = employees.stream()
                .flatMap(e -> e.skills.stream())
                .distinct()
                .sorted()
                .collect(Collectors.toList());

            double totalSalary = employees.stream()
                .mapToDouble(e -> e.salary)
                .sum();

            double averageSalary = employees.isEmpty()
                ? 0.0
                : totalSalary / employees.size();

            result.add(
                new Department(
                    entry.getKey(),
                    employees,
                    employeeNames,
                    skills,
                    totalSalary,
                    averageSalary
                )
            );
        }

        return result;
    }

    private static String getDepartment(Employee employee) {
        // The demonstration assigns departments through the ID mapping.
        return switch (employee.id) {
            case 1, 2 -> "Engineering";
            case 3, 4 -> "Security";
            default -> throw new IllegalArgumentException(
                "Department mapping is missing for employee ID: "
                    + employee.id
            );
        };
    }

    private static List<String> normalizeSkills(List<String> skills) {
        TreeSet<String> unique = new TreeSet<>();

        for (String skill : skills) {
            if (skill == null || skill.trim().isEmpty()) {
                throw new IllegalArgumentException("Invalid skill.");
            }

            unique.add(skill.trim());
        }

        return new ArrayList<>(unique);
    }

    private static String quote(String value) {
        StringBuilder output = new StringBuilder("\"");

        for (char c : value.toCharArray()) {
            switch (c) {
                case '"' -> output.append("\\\"");
                case '\\' -> output.append("\\\\");
                case '\n' -> output.append("\\n");
                case '\r' -> output.append("\\r");
                case '\t' -> output.append("\\t");
                default -> {
                    if (c < 32) {
                        output.append(String.format("\\u%04x", (int) c));
                    } else {
                        output.append(c);
                    }
                }
            }
        }

        return output.append('"').toString();
    }

    private static String stringArray(List<String> values) {
        return values.stream()
            .map(AdvancedDataTransformation::quote)
            .collect(Collectors.joining(", ", "[", "]"));
    }

    private static void printResult(List<Department> departments) {
        int totalEmployees = departments.stream()
            .mapToInt(d -> d.employees.size())
            .sum();

        System.out.println("{");
        System.out.println("  \"department_count\": " + departments.size() + ",");
        System.out.println("  \"total_employees\": " + totalEmployees + ",");
        System.out.println("  \"departments\": [");

        for (int i = 0; i < departments.size(); i++) {
            Department department = departments.get(i);

            System.out.println("    {");
            System.out.println(
                "      \"department\": " + quote(department.name) + ","
            );

            System.out.println(
                "      \"employee_count\": "
                    + department.employees.size() + ","
            );

            System.out.println("      \"employees\": [");

            for (int j = 0; j < department.employees.size(); j++) {
                Employee employee = department.employees.get(j);

                System.out.printf(
                    "        {\"id\": %d, \"employee\": %s, "
                        + "\"salary\": %.2f, \"skills\": %s}%s%n",
                    employee.id,
                    quote(employee.name),
                    employee.salary,
                    stringArray(employee.skills),
                    j + 1 < department.employees.size() ? "," : ""
                );
            }

            System.out.println("      ],");

            System.out.println(
                "      \"employee_names\": "
                    + stringArray(department.employeeNames) + ","
            );

            System.out.println(
                "      \"employee_names_string\": "
                    + quote(String.join(", ", department.employeeNames)) + ","
            );

            System.out.println(
                "      \"skills\": " + stringArray(department.skills) + ","
            );

            System.out.printf(
                "      \"average_salary\": %.2f,%n",
                department.averageSalary
            );

            System.out.printf(
                "      \"total_salary\": %.2f%n",
                department.totalSalary
            );

            System.out.print("    }");

            if (i + 1 < departments.size()) {
                System.out.print(",");
            }

            System.out.println();
        }

        System.out.println("  ]");
        System.out.println("}");
    }

    public static void main(String[] args) {
        try {
            List<Employee> records = List.of(
                new Employee(
                    1, "Alice", 90000,
                    List.of("Python", "SQL", "Docker")
                ),
                new Employee(
                    2, "Bob", 85000,
                    List.of("JavaScript", "SQL")
                ),
                new Employee(
                    3, "Charlie", 95000,
                    List.of("Python", "Cryptography")
                ),
                new Employee(
                    4, "David", 88000,
                    List.of("Linux", "Python")
                )
            );

            printResult(transformRecords(records));

        } catch (IllegalArgumentException | NullPointerException error) {
            System.err.println(
                "Transformation error: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}
