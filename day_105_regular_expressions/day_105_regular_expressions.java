import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.regex.PatternSyntaxException;

/**
 * Regular Expression Toolkit.
 * Java 17 implementation.
 */
public class RegexToolkit {

    private static final int MAX_PATTERN_LENGTH = 4096;
    private static final int MAX_TEXT_LENGTH = 1_000_000;
    private static final int MAX_REPLACEMENT_LENGTH = 1_000_000;

    private static void validateInputs(
            String pattern,
            String text,
            String replacement) {

        if (pattern == null || pattern.isEmpty()) {
            throw new IllegalArgumentException(
                "Pattern must be a non-empty string."
            );
        }

        if (pattern.length() > MAX_PATTERN_LENGTH) {
            throw new IllegalArgumentException(
                "Pattern exceeds maximum length."
            );
        }

        if (text == null || text.length() > MAX_TEXT_LENGTH) {
            throw new IllegalArgumentException(
                "Input text is invalid or exceeds maximum length."
            );
        }

        if (replacement != null &&
                replacement.length() > MAX_REPLACEMENT_LENGTH) {
            throw new IllegalArgumentException(
                "Replacement exceeds maximum length."
            );
        }
    }

    private static String quote(String value) {
        StringBuilder result = new StringBuilder("\"");

        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);

            switch (c) {
                case '"':
                    result.append("\\\"");
                    break;
                case '\\':
                    result.append("\\\\");
                    break;
                case '\n':
                    result.append("\\n");
                    break;
                case '\r':
                    result.append("\\r");
                    break;
                case '\t':
                    result.append("\\t");
                    break;
                case '\b':
                    result.append("\\b");
                    break;
                case '\f':
                    result.append("\\f");
                    break;
                default:
                    if (c < 32) {
                        result.append(String.format("\\u%04x", (int) c));
                    } else {
                        result.append(c);
                    }
            }
        }

        return result.append('"').toString();
    }

    private static String execute(
            String operation,
            String regex,
            String text,
            String replacement) {

        validateInputs(regex, text, replacement);

        Pattern compiled;

        try {
            compiled = Pattern.compile(regex);
        } catch (PatternSyntaxException error) {
            throw new IllegalArgumentException(
                "Invalid regular expression: " + error.getDescription()
            );
        }

        if (operation.equals("match")) {
            Matcher matcher = compiled.matcher(text);
            boolean matched = matcher.find();

            StringBuilder output = new StringBuilder();

            output.append("{\"operation\":\"match\"");
            output.append(",\"matched\":").append(matched);

            if (matched) {
                output.append(",\"match\":").append(quote(matcher.group()));
                output.append(",\"span\":[")
                      .append(matcher.start()).append(",")
                      .append(matcher.end()).append("]");

                output.append(",\"groups\":[");

                for (int i = 1; i <= matcher.groupCount(); i++) {
                    if (i > 1) output.append(",");

                    String group = matcher.group(i);

                    output.append(
                        group == null ? "null" : quote(group)
                    );
                }

                output.append("]");
            } else {
                output.append(",\"match\":null");
                output.append(",\"span\":null");
                output.append(",\"groups\":[]");
            }

            return output.append("}").toString();
        }

        if (operation.equals("validate")) {
            boolean valid = compiled.matcher(text).matches();

            return "{\"operation\":\"validate\",\"valid\":" +
                valid + "}";
        }

        if (operation.equals("extract")) {
            Matcher matcher = compiled.matcher(text);
            List<String> matches = new ArrayList<>();

            while (matcher.find()) {
                StringBuilder item = new StringBuilder();

                item.append("{\"match\":").append(quote(matcher.group()));

                item.append(",\"span\":[")
                    .append(matcher.start()).append(",")
                    .append(matcher.end()).append("]");

                item.append(",\"groups\":[");

                for (int i = 1; i <= matcher.groupCount(); i++) {
                    if (i > 1) item.append(",");

                    String group = matcher.group(i);

                    item.append(
                        group == null ? "null" : quote(group)
                    );
                }

                item.append("]}");
                matches.add(item.toString());
            }

            return "{\"operation\":\"extract\",\"count\":" +
                matches.size() +
                ",\"matches\":[" +
                String.join(",", matches) +
                "]}";
        }

        if (operation.equals("transform")) {
            if (replacement == null) {
                throw new IllegalArgumentException(
                    "Transformation requires a replacement string."
                );
            }

            Matcher matcher = compiled.matcher(text);
            String transformed = matcher.replaceAll(replacement);

            matcher.reset();

            int count = 0;

            while (matcher.find()) {
                count++;
            }

            return "{\"operation\":\"transform\"" +
                ",\"original\":" + quote(text) +
                ",\"transformed\":" + quote(transformed) +
                ",\"replacements\":" + count +
                "}";
        }

        throw new IllegalArgumentException(
            "Unsupported operation: " + operation
        );
    }

    public static void main(String[] args) {
        if (args.length < 3 || args.length > 4) {
            System.err.println(
                "Usage: java RegexToolkit " +
                "<match|extract|validate|transform> " +
                "<pattern> <text> [replacement]"
            );
            System.exit(1);
        }

        try {
            String operation = args[0];
            String pattern = args[1];
            String text = args[2];
            String replacement = args.length == 4 ? args[3] : null;

            if (operation.equals("transform") && replacement == null) {
                throw new IllegalArgumentException(
                    "Transform requires a replacement argument."
                );
            }

            System.out.println(
                execute(operation, pattern, text, replacement)
            );

        } catch (IllegalArgumentException error) {
            System.err.println(
                "{\"error\":" + quote(error.getMessage()) + "}"
            );
            System.exit(1);
        }
    }
}
