#include <algorithm>
#include <iostream>
#include <regex>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

constexpr size_t MAX_PATTERN_LENGTH = 4096;
constexpr size_t MAX_TEXT_LENGTH = 1000000;
constexpr size_t MAX_REPLACEMENT_LENGTH = 1000000;

void validateInputs(
    const string& pattern,
    const string& text,
    const string& replacement
) {
    if (pattern.empty()) {
        throw invalid_argument("Pattern must not be empty.");
    }

    if (pattern.size() > MAX_PATTERN_LENGTH) {
        throw invalid_argument("Pattern exceeds maximum length.");
    }

    if (text.size() > MAX_TEXT_LENGTH) {
        throw invalid_argument("Input text exceeds maximum length.");
    }

    if (replacement.size() > MAX_REPLACEMENT_LENGTH) {
        throw invalid_argument("Replacement exceeds maximum length.");
    }
}

string jsonEscape(const string& input) {
    string output;

    for (unsigned char c : input) {
        switch (c) {
            case '"': output += "\\\""; break;
            case '\\': output += "\\\\"; break;
            case '\n': output += "\\n"; break;
            case '\r': output += "\\r"; break;
            case '\t': output += "\\t"; break;
            case '\b': output += "\\b"; break;
            case '\f': output += "\\f"; break;
            default:
                if (c < 0x20) {
                    const char hex[] = "0123456789abcdef";
                    output += "\\u00";
                    output += hex[c >> 4];
                    output += hex[c & 15];
                } else {
                    output += static_cast<char>(c);
                }
        }
    }

    return output;
}

string quote(const string& value) {
    return "\"" + jsonEscape(value) + "\"";
}

string execute(
    const string& operation,
    const string& pattern,
    const string& text,
    const string& replacement
) {
    validateInputs(pattern, text, replacement);

    regex compiled;

    try {
        compiled = regex(pattern, regex_constants::ECMAScript);
    } catch (const regex_error& error) {
        throw invalid_argument(
            string("Invalid regular expression: ") + error.what()
        );
    }

    smatch result;

    if (operation == "match") {
        bool matched = regex_search(text, result, compiled);

        string output =
            "{\"operation\":\"match\",\"matched\":" +
            string(matched ? "true" : "false");

        if (matched) {
            output += ",\"match\":" + quote(result.str());
            output += ",\"span\":[" +
                to_string(result.position()) + "," +
                to_string(result.position() + result.length()) + "]";
            output += ",\"groups\":[";

            for (size_t i = 1; i < result.size(); ++i) {
                if (i > 1) output += ",";
                output += result[i].matched
                    ? quote(result[i].str())
                    : "null";
            }

            output += "]";
        } else {
            output += ",\"match\":null,\"span\":null,\"groups\":[]";
        }

        return output + "}";
    }

    if (operation == "validate") {
        regex fullMatch(
            "^(?:" + pattern + ")$",
            regex_constants::ECMAScript
        );

        bool valid = regex_match(text, fullMatch);

        return "{\"operation\":\"validate\",\"valid\":" +
            string(valid ? "true" : "false") + "}";
    }

    if (operation == "extract") {
        sregex_iterator current(text.begin(), text.end(), compiled);
        sregex_iterator end;

        string output =
            "{\"operation\":\"extract\",\"count\":";

        vector<string> matches;

        for (; current != end; ++current) {
            const smatch& match = *current;

            string item = "{\"match\":" + quote(match.str());

            item += ",\"span\":[" +
                to_string(match.position()) + "," +
                to_string(match.position() + match.length()) + "]";

            item += ",\"groups\":[";

            for (size_t i = 1; i < match.size(); ++i) {
                if (i > 1) item += ",";
                item += match[i].matched
                    ? quote(match[i].str())
                    : "null";
            }

            item += "]}";
            matches.push_back(item);
        }

        output += to_string(matches.size()) + ",\"matches\":[";

        for (size_t i = 0; i < matches.size(); ++i) {
            if (i > 0) output += ",";
            output += matches[i];
        }

        return output + "]}";
    }

    if (operation == "transform") {
        if (replacement.empty()) {
            throw invalid_argument(
                "Transformation requires a non-empty replacement."
            );
        }

        string transformed = regex_replace(text, compiled, replacement);

        size_t count = 0;
        auto current = sregex_iterator(text.begin(), text.end(), compiled);
        auto end = sregex_iterator();

        for (; current != end; ++current) {
            ++count;
        }

        return
            "{\"operation\":\"transform\",\"original\":" +
            quote(text) +
            ",\"transformed\":" +
            quote(transformed) +
            ",\"replacements\":" +
            to_string(count) + "}";
    }

    throw invalid_argument("Unsupported operation.");
}

int main(int argc, char* argv[]) {
    if (argc < 4 || argc > 5) {
        cerr << "Usage: regex <match|extract|validate|transform> "
             << "<pattern> <text> [replacement]\n";
        return 1;
    }

    try {
        string operation = argv[1];
        string pattern = argv[2];
        string text = argv[3];
        string replacement = argc == 5 ? argv[4] : "";

        if (operation == "transform" && argc != 5) {
            throw invalid_argument(
                "Transform requires a replacement argument."
            );
        }

        cout << execute(
            operation,
            pattern,
            text,
            replacement
        ) << '\n';

    } catch (const exception& error) {
        cerr << "{\"error\":\""
             << jsonEscape(error.what())
             << "\"}\n";
        return 1;
    }

    return 0;
}
