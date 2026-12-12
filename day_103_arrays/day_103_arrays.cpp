#include <iostream>
#include <vector>
#include <utility>
#include <limits>
#include <stdexcept>
#include <cstdint>
#include <iomanip>

using namespace std;

constexpr size_t MAX_ELEMENTS = 1000000;

using Matrix = vector<vector<int32_t>>;
using Position = pair<size_t, size_t>;

void validateMatrix(const Matrix& matrix) {
    if (matrix.empty()) {
        throw invalid_argument("Matrix must contain at least one row.");
    }

    const size_t columns = matrix.front().size();

    if (columns == 0) {
        throw invalid_argument("Matrix rows cannot be empty.");
    }

    for (const auto& row : matrix) {
        if (row.size() != columns) {
            throw invalid_argument("Matrix must be rectangular.");
        }
    }
}

int32_t getElement(
    const Matrix& matrix,
    size_t row,
    size_t column
) {
    validateMatrix(matrix);

    if (row >= matrix.size() ||
        column >= matrix.front().size()) {
        throw out_of_range("Array index out of bounds.");
    }

    return matrix[row][column];
}

vector<Position> searchElement(
    const Matrix& matrix,
    int32_t target
) {
    validateMatrix(matrix);

    vector<Position> positions;

    for (size_t row = 0; row < matrix.size(); ++row) {
        for (size_t column = 0;
             column < matrix[row].size();
             ++column) {

            if (matrix[row][column] == target) {
                positions.emplace_back(row, column);
            }
        }
    }

    return positions;
}

vector<int32_t> unnestArray(const Matrix& matrix) {
    validateMatrix(matrix);

    vector<int32_t> flattened;
    flattened.reserve(matrix.size() * matrix.front().size());

    for (const auto& row : matrix) {
        flattened.insert(
            flattened.end(),
            row.begin(),
            row.end()
        );
    }

    return flattened;
}

int32_t readInteger(const string& prompt) {
    int64_t value;

    cout << prompt;

    if (!(cin >> value)) {
        throw invalid_argument("Invalid integer input.");
    }

    if (value < numeric_limits<int32_t>::min() ||
        value > numeric_limits<int32_t>::max()) {
        throw out_of_range("Value exceeds signed 32-bit integer range.");
    }

    return static_cast<int32_t>(value);
}

void displayInformation(const Matrix& matrix) {
    validateMatrix(matrix);

    const size_t rows = matrix.size();
    const size_t columns = matrix.front().size();

    cout << "\nARRAY INFORMATION\n";
    cout << "-----------------\n";
    cout << "Data type      : 2D integer array (int32)\n";
    cout << "Dimensions     : " << rows << " x " << columns << '\n';
    cout << "Total elements : " << rows * columns << '\n';
    cout << "C++ type       : vector<vector<int32_t>>\n";

    cout << "\nORIGINAL ARRAY\n";

    for (const auto& row : matrix) {
        for (int32_t value : row) {
            cout << setw(8) << value;
        }
        cout << '\n';
    }

    cout << "\nSEARCHING\n";

    int32_t target = readInteger("Enter value to search: ");

    const auto positions = searchElement(matrix, target);

    if (positions.empty()) {
        cout << "Value " << target << " not found.\n";
    } else {
        cout << "Value " << target << " found at:\n";

        for (const auto& position : positions) {
            cout << "Row " << position.first
                 << ", Column " << position.second << '\n';
        }
    }

    cout << "\nUNNESTED ARRAY\n";

    const auto flattened = unnestArray(matrix);

    cout << "[";
    for (size_t i = 0; i < flattened.size(); ++i) {
        cout << flattened[i];

        if (i + 1 < flattened.size()) {
            cout << ", ";
        }
    }
    cout << "]\n";

    cout << "\nUNNESTED ELEMENT INDEXING\n";

    for (size_t i = 0; i < flattened.size(); ++i) {
        cout << "Index " << i << ": "
             << flattened[i] << '\n';
    }
}

int main() {
    try {
        const int32_t rowsInput = readInteger("Enter number of rows: ");
        const int32_t columnsInput = readInteger("Enter number of columns: ");

        if (rowsInput <= 0 || columnsInput <= 0) {
            throw invalid_argument("Dimensions must be positive.");
        }

        const size_t rows = static_cast<size_t>(rowsInput);
        const size_t columns = static_cast<size_t>(columnsInput);

        if (rows > MAX_ELEMENTS / columns) {
            throw length_error("Matrix exceeds maximum allowed size.");
        }

        Matrix matrix(rows, vector<int32_t>(columns));

        cout << "Enter " << rows * columns
             << " integer elements:\n";

        for (size_t row = 0; row < rows; ++row) {
            for (size_t column = 0; column < columns; ++column) {
                matrix[row][column] = readInteger(
                    "Element [" + to_string(row) +
                    "][" + to_string(column) + "]: "
                );
            }
        }

        const int32_t selectedRow =
            readInteger("Enter row index (zero-based): ");

        const int32_t selectedColumn =
            readInteger("Enter column index (zero-based): ");

        cout << '\n';

        if (selectedRow < 0 || selectedColumn < 0) {
            cout << "Indexing error: Index cannot be negative.\n";
        } else {
            try {
                cout << "Selected element: "
                     << getElement(
                            matrix,
                            static_cast<size_t>(selectedRow),
                            static_cast<size_t>(selectedColumn)
                        )
                     << '\n';
            } catch (const out_of_range& error) {
                cout << "Indexing error: " << error.what() << '\n';
            }
        }

        displayInformation(matrix);

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
