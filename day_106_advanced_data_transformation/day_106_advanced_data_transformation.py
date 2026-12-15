#!/usr/bin/env python3
"""
Advanced Data Transformation
Demonstrates STRING_AGG, ARRAY_AGG, JSON aggregation,
grouping, filtering, sorting, and nested transformations.
"""

import json
import sys
from collections import defaultdict
from typing import Any


def transform_records(records: list[dict[str, Any]]) -> dict[str, Any]:
    if not isinstance(records, list):
        raise TypeError("Records must be a list.")

    groups = defaultdict(list)
    seen_ids = set()

    for record in records:
        if not isinstance(record, dict):
            raise ValueError("Every record must be an object.")

        required = {"id", "department", "employee", "salary", "skills"}

        if not required.issubset(record):
            raise ValueError("Record contains missing required fields.")

        record_id = record["id"]
        department = record["department"]
        employee = record["employee"]
        salary = record["salary"]
        skills = record["skills"]

        if not isinstance(record_id, int) or isinstance(record_id, bool):
            raise ValueError("ID must be an integer.")

        if record_id in seen_ids:
            raise ValueError(f"Duplicate record ID: {record_id}")

        seen_ids.add(record_id)

        if not isinstance(department, str) or not department.strip():
            raise ValueError("Department cannot be empty.")

        if not isinstance(employee, str) or not employee.strip():
            raise ValueError("Employee cannot be empty.")

        if not isinstance(salary, (int, float)) or isinstance(salary, bool):
            raise ValueError("Salary must be numeric.")

        if salary < 0:
            raise ValueError("Salary cannot be negative.")

        if not isinstance(skills, list):
            raise ValueError("Skills must be a list.")

        if not all(isinstance(skill, str) and skill.strip() for skill in skills):
            raise ValueError("Every skill must be a non-empty string.")

        normalized = {
            "id": record_id,
            "employee": employee.strip(),
            "salary": salary,
            "skills": sorted(set(skill.strip() for skill in skills)),
        }

        groups[department.strip()].append(normalized)

    result = []

    for department in sorted(groups):
        employees = sorted(
            groups[department],
            key=lambda item: (item["salary"], item["employee"])
        )

        employee_names = [item["employee"] for item in employees]

        all_skills = sorted({
            skill
            for employee in employees
            for skill in employee["skills"]
        })

        average_salary = (
            sum(item["salary"] for item in employees) / len(employees)
            if employees else 0
        )

        department_json = {
            "department": department,
            "employee_count": len(employees),
            "employees": employees,
            "employee_names": employee_names,
            "employee_names_string": ", ".join(employee_names),
            "skills": all_skills,
            "average_salary": round(average_salary, 2),
            "total_salary": sum(item["salary"] for item in employees),
        }

        result.append(department_json)

    return {
        "department_count": len(result),
        "total_employees": sum(
            item["employee_count"] for item in result
        ),
        "departments": result,
    }


def main() -> None:
    sample_data = [
        {
            "id": 1,
            "department": "Engineering",
            "employee": "Alice",
            "salary": 90000,
            "skills": ["Python", "SQL", "Docker"],
        },
        {
            "id": 2,
            "department": "Engineering",
            "employee": "Bob",
            "salary": 85000,
            "skills": ["JavaScript", "SQL"],
        },
        {
            "id": 3,
            "department": "Security",
            "employee": "Charlie",
            "salary": 95000,
            "skills": ["Python", "Cryptography"],
        },
        {
            "id": 4,
            "department": "Security",
            "employee": "David",
            "salary": 88000,
            "skills": ["Linux", "Python"],
        },
    ]

    try:
        result = transform_records(sample_data)
        print(json.dumps(result, indent=4, ensure_ascii=False))

    except (TypeError, ValueError) as error:
        print(f"Transformation error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
