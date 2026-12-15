"use strict";

/**
 * Advanced Data Transformation
 * Implements grouped aggregation, string aggregation,
 * array aggregation, and nested JSON aggregation.
 */

function transformRecords(records) {
    if (!Array.isArray(records)) {
        throw new TypeError("Records must be an array.");
    }

    const groups = new Map();
    const seenIds = new Set();

    for (const record of records) {
        if (
            record === null ||
            typeof record !== "object" ||
            Array.isArray(record)
        ) {
            throw new TypeError("Every record must be an object.");
        }

        const required = [
            "id",
            "department",
            "employee",
            "salary",
            "skills"
        ];

        for (const field of required) {
            if (!Object.hasOwn(record, field)) {
                throw new Error(`Missing required field: ${field}`);
            }
        }

        const {
            id,
            department,
            employee,
            salary,
            skills
        } = record;

        if (!Number.isSafeInteger(id)) {
            throw new TypeError("ID must be a safe integer.");
        }

        if (seenIds.has(id)) {
            throw new Error(`Duplicate record ID: ${id}`);
        }

        seenIds.add(id);

        if (
            typeof department !== "string" ||
            !department.trim()
        ) {
            throw new TypeError("Invalid department.");
        }

        if (
            typeof employee !== "string" ||
            !employee.trim()
        ) {
            throw new TypeError("Invalid employee.");
        }

        if (
            typeof salary !== "number" ||
            !Number.isFinite(salary) ||
            salary < 0
        ) {
            throw new TypeError("Invalid salary.");
        }

        if (
            !Array.isArray(skills) ||
            !skills.every(
                skill => typeof skill === "string" && skill.trim()
            )
        ) {
            throw new TypeError("Invalid skills array.");
        }

        const departmentName = department.trim();

        if (!groups.has(departmentName)) {
            groups.set(departmentName, []);
        }

        groups.get(departmentName).push({
            id,
            employee: employee.trim(),
            salary,
            skills: [...new Set(
                skills.map(skill => skill.trim())
            )].sort()
        });
    }

    const departments = [];

    for (const [department, employees] of groups) {
        employees.sort(
            (a, b) =>
                a.salary - b.salary ||
                a.employee.localeCompare(b.employee)
        );

        const employeeNames = employees.map(
            employee => employee.employee
        );

        const skills = [
            ...new Set(
                employees.flatMap(employee => employee.skills)
            )
        ].sort();

        const totalSalary = employees.reduce(
            (sum, employee) => sum + employee.salary,
            0
        );

        departments.push({
            department,
            employee_count: employees.length,
            employees,
            employee_names: employeeNames,
            employee_names_string: employeeNames.join(", "),
            skills,
            average_salary: Number(
                (totalSalary / employees.length).toFixed(2)
            ),
            total_salary: totalSalary
        });
    }

    departments.sort(
        (a, b) => a.department.localeCompare(b.department)
    );

    return {
        department_count: departments.length,
        total_employees: departments.reduce(
            (sum, department) => sum + department.employee_count,
            0
        ),
        departments
    };
}

function main() {
    const records = [
        {
            id: 1,
            department: "Engineering",
            employee: "Alice",
            salary: 90000,
            skills: ["Python", "SQL", "Docker"]
        },
        {
            id: 2,
            department: "Engineering",
            employee: "Bob",
            salary: 85000,
            skills: ["JavaScript", "SQL"]
        },
        {
            id: 3,
            department: "Security",
            employee: "Charlie",
            salary: 95000,
            skills: ["Python", "Cryptography"]
        },
        {
            id: 4,
            department: "Security",
            employee: "David",
            salary: 88000,
            skills: ["Linux", "Python"]
        }
    ];

    try {
        const result = transformRecords(records);

        console.log(JSON.stringify(result, null, 4));
    } catch (error) {
        console.error(`Transformation error: ${error.message}`);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = { transformRecords };
