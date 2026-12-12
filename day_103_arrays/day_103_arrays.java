import java.util.ArrayList;
import java.util.List;
import java.util.Scanner;

/**
 * Array data types, indexing, searching, and unnesting.
 * Compatible with Java 17.
 */
public class ArrayOperations {

    private static final int MAX_ELEMENTS = 1_000_000;

    private static void validateMatrix(int[][] matrix) {
        if (matrix == null || matrix.length == 0) {
            throw new IllegalArgumentException(
                "Matrix must contain at least one row."
            );
        }

        if (matrix[0] == null || matrix[0].length == 0) {
            throw new IllegalArgumentException(
                "Matrix rows cannot be empty."
            );
        }

        int columns = matrix[0].length;

        for (int[] row : matrix) {
            if (row == null || row.length != columns) {
                throw new IllegalArgumentException(
                    "Matrix must be rectangular."
                );
            }
        }
    }

    private static int getElement(
        int[][] matrix,
        int row,
        int column
    ) {
        validateMatrix(matrix);

        if (row < 0 || row >= matrix.length ||
            column < 0 || column >= matrix[0].length) {
            throw new IndexOutOfBoundsException(
                "Array index out of bounds."
            );
        }

        return matrix[row][column];
    }

    private static List<int[]> searchElement(
        int[][] matrix,
        int target
    ) {
        validateMatrix(matrix);

        List<int[]> positions = new ArrayList<>();

        for (int row = 0; row < matrix.length; row++) {
            for (int column = 0;
                 column < matrix[row].length;
                 column++) {

                if (matrix[row][column] == target) {
                    positions.add(new int[]{row, column});
                }
            }
        }

        return positions;
    }

    private static int[] unnestArray(int[][] matrix) {
        validateMatrix(matrix);

        int rows = matrix.length;
        int columns = matrix[0].length;

        int[] flattened = new int[rows * columns];

        int index = 0;

        for (int[] row : matrix) {
            for (int value : row) {
                flattened[index++] = value;
            }
        }

        return flattened;
    }

    private static int readInteger(
        Scanner scanner,
        String prompt
    ) {
        System.out.print(prompt);

        if (!scanner.hasNextLong()) {
            throw new IllegalArgumentException(
                "Invalid integer input."
            );
        }

        long value = scanner.nextLong();

        if (value < Integer.MIN_VALUE ||
            value > Integer.MAX_VALUE) {
            throw new IllegalArgumentException(
                "Value exceeds signed 32-bit integer range."
            );
        }

        return (int) value;
    }

    private static void displayInformation(int[][] matrix) {
        validateMatrix(matrix);

        int rows = matrix.length;
        int columns = matrix[0].length;

        System.out.println("\nARRAY INFORMATION");
        System.out.println("-----------------");
        System.out.println("Data type      : 2D integer array (int32)");
        System.out.println("Dimensions     : " + rows + " x " + columns);
        System.out.println("Total elements : " + (rows * columns));
        System.out.println("Java type      : int[][]");

        System.out.println("\nORIGINAL ARRAY");

        for (int[] row : matrix) {
            for (int value : row) {
                System.out.printf("%8d", value);
            }
            System.out.println();
        }

        System.out.println("\nSEARCHING");

        Scanner scanner = new Scanner(System.in);
        int target = readInteger(scanner, "Enter value to search: ");

        List<int[]> positions = searchElement(matrix, target);

        if (positions.isEmpty()) {
            System.out.println("Value " + target + " not found.");
        } else {
            System.out.println("Value " + target + " found at:");

            for (int[] position : positions) {
                System.out.println(
                    "Row " + position[0] +
                    ", Column " + position[1]
                );
            }
        }

        System.out.println("\nUNNESTED ARRAY");

        int[] flattened = unnestArray(matrix);

        System.out.print("[");
        for (int i = 0; i < flattened.length; i++) {
            System.out.print(flattened[i]);

            if (i < flattened.length - 1) {
                System.out.print(", ");
            }
        }
        System.out.println("]");

        System.out.println("\nUNNESTED ELEMENT INDEXING");

        for (int i = 0; i < flattened.length; i++) {
            System.out.println(
                "Index " + i + ": " + flattened[i]
            );
        }
    }

    public static void main(String[] args) {
        try (Scanner scanner = new Scanner(System.in)) {

            int rows = readInteger(scanner, "Enter number of rows: ");
            int columns = readInteger(
                scanner,
                "Enter number of columns: "
            );

            if (rows <= 0 || columns <= 0) {
                throw new IllegalArgumentException(
                    "Dimensions must be positive."
                );
            }

            if ((long) rows * columns > MAX_ELEMENTS) {
                throw new IllegalArgumentException(
                    "Matrix exceeds maximum allowed size."
                );
            }

            int[][] matrix = new int[rows][columns];

            System.out.println(
                "Enter " + ((long) rows * columns) +
                " integer elements:"
            );

            for (int row = 0; row < rows; row++) {
                for (int column = 0; column < columns; column++) {
                    matrix[row][column] = readInteger(
                        scanner,
                        "Element [" + row + "][" + column + "]: "
                    );
                }
            }

            int selectedRow = readInteger(
                scanner,
                "Enter row index (zero-based): "
            );

            int selectedColumn = readInteger(
                scanner,
                "Enter column index (zero-based): "
            );

            try {
                int selected = getElement(
                    matrix,
                    selectedRow,
                    selectedColumn
                );

                System.out.println(
                    "\nSelected element: " + selected
                );

            } catch (IndexOutOfBoundsException error) {
                System.out.println(
                    "\nIndexing error: " + error.getMessage()
                );
            }

            displayInformation(matrix);

        } catch (IllegalArgumentException error) {
            System.err.println("Error: " + error.getMessage());
            System.exit(1);
        }
    }
}
