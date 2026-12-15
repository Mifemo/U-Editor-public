import Foundation

/// Richer starter files for the top languages (Welcome ▸ New From Template ▸ Starters). Data only: add a row to add one.
extension NewFileTemplate {
    private static func starter(_ ext: String, _ id: String, _ title: String, _ subtitle: String, _ symbol: String,
                                _ contents: String) -> NewFileTemplate {
        NewFileTemplate(id: "starter-\(id)", title: title, subtitle: subtitle, fileExtension: ext,
                        symbol: symbol, category: .starters, contents: contents)
    }

    static let starters: [NewFileTemplate] = [
        starter("py", "python-cli", "Python CLI", "argparse command-line tool", "terminal", #"""
        #!/usr/bin/env python3
        """Describe what this tool does."""
        import argparse


        def main() -> int:
            parser = argparse.ArgumentParser(description=__doc__)
            parser.add_argument("name", help="who to greet")
            parser.add_argument("-v", "--verbose", action="store_true")
            args = parser.parse_args()
            print(f"Hello, {args.name}!")
            return 0


        if __name__ == "__main__":
            raise SystemExit(main())

        """#),
        starter("py", "python-test", "Python Tests", "unittest test case", "checkmark.seal", #"""
        import unittest


        class ExampleTests(unittest.TestCase):
            def test_addition(self):
                self.assertEqual(1 + 1, 2)


        if __name__ == "__main__":
            unittest.main()

        """#),
        starter("swift", "swift-cli", "Swift CLI", "Reads arguments, exits with a status", "terminal", #"""
        import Foundation

        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let name = arguments.first else {
            FileHandle.standardError.write(Data("usage: tool <name>\n".utf8))
            exit(64)
        }
        print("Hello, \(name)!")

        """#),
        starter("js", "node-script", "Node Script", "Async main with error handling", "curlybraces", #"""
        'use strict';

        async function main() {
          const [name = 'World'] = process.argv.slice(2);
          console.log(`Hello, ${name}!`);
        }

        main().catch((error) => {
          console.error(error);
          process.exitCode = 1;
        });

        """#),
        starter("ts", "ts-module", "TypeScript Module", "Interface, class and export", "curlybraces", #"""
        export interface Greeter {
          greet(name: string): string;
        }

        export class PoliteGreeter implements Greeter {
          greet(name: string): string {
            return `Good day, ${name}.`;
          }
        }

        """#),
        starter("go", "go-http", "Go HTTP Server", "net/http server on :8080", "network", #"""
        package main

        import (
        	"fmt"
        	"log"
        	"net/http"
        )

        func main() {
        	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        		fmt.Fprintln(w, "Hello, World!")
        	})
        	log.Fatal(http.ListenAndServe(":8080", nil))
        }

        """#),
        starter("rs", "rust-lib", "Rust Module", "Struct with a unit test", "gearshape.2", #"""
        pub struct Counter {
            value: u32,
        }

        impl Counter {
            pub fn new() -> Self {
                Self { value: 0 }
            }

            pub fn increment(&mut self) -> u32 {
                self.value += 1;
                self.value
            }
        }

        #[cfg(test)]
        mod tests {
            use super::*;

            #[test]
            fn increments() {
                let mut counter = Counter::new();
                assert_eq!(counter.increment(), 1);
            }
        }

        """#),
        starter("cpp", "cpp-class", "C++ Class", "Class with a vector and main", "plus.square", #"""
        #include <iostream>
        #include <string>
        #include <vector>

        class Greeter {
        public:
            explicit Greeter(std::string greeting) : greeting_(std::move(greeting)) {}
            void greet(const std::vector<std::string>& names) const {
                for (const auto& name : names) std::cout << greeting_ << ", " << name << "!\n";
            }

        private:
            std::string greeting_;
        };

        int main() {
            Greeter("Hello").greet({"World"});
            return 0;
        }

        """#),
        starter("java", "java-record", "Java Record", "Record, stream and main", "cup.and.saucer", #"""
        import java.util.List;

        public class Main {
            record Person(String name, int age) {}

            public static void main(String[] args) {
                List<Person> people = List.of(new Person("Ada", 36), new Person("Alan", 41));
                people.stream().filter(p -> p.age() > 40).forEach(p -> System.out.println(p.name()));
            }
        }

        """#),
        starter("sh", "shell-options", "Shell Script With Options", "getopts and usage text", "terminal", #"""
        #!/usr/bin/env bash
        set -euo pipefail

        usage() { echo "usage: $0 [-v] [-o output] input" >&2; exit 64; }

        verbose=0 output=""
        while getopts "vo:" opt; do
          case "$opt" in
            v) verbose=1 ;;
            o) output="$OPTARG" ;;
            *) usage ;;
          esac
        done
        shift $((OPTIND - 1))
        [ $# -eq 1 ] || usage

        [ "$verbose" -eq 1 ] && echo "reading $1" >&2
        cat "$1" > "${output:-/dev/stdout}"

        """#),
        starter("r", "r-analysis", "R Analysis", "Data frame, summary and plot cells", "chart.xyaxis.line", #"""
        # %% Load data
        df <- data.frame(x = 1:10, y = (1:10)^2)

        # %% Summary
        summary(df)

        # %% Plot
        plot(df$x, df$y, type = "b", main = "y = x^2")

        """#),
        starter("jl", "julia-script", "Julia Script", "Function, broadcast and cells", "function", #"""
        # %% Define
        square(x) = x^2

        # %% Use
        xs = 1:10
        ys = square.(xs)
        println(sum(ys))

        """#),
        starter("m", "matlab-script", "MATLAB / Octave Script", "Cells with %% and a plot", "function", #"""
        %% Data
        x = linspace(0, 2*pi, 100);
        y = sin(x);

        %% Plot
        plot(x, y);
        title('sin(x)');
        xlabel('x');

        """#),
        starter("html", "html-app", "Web Page With Script", "HTML, CSS and JavaScript in one file", "globe", #"""
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>Untitled</title>
          <style>
            body { font-family: system-ui, sans-serif; margin: 2rem auto; max-width: 40rem; }
          </style>
        </head>
        <body>
          <h1>Hello, World!</h1>
          <button id="button">Click me</button>
          <script>
            document.getElementById('button').addEventListener('click', () => alert('Hello!'));
          </script>
        </body>
        </html>

        """#),
        starter("sql", "sql-schema", "SQL Schema", "Tables, index and sample query", "cylinder", #"""
        CREATE TABLE users (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE INDEX users_name ON users (name);

        SELECT id, name FROM users ORDER BY created_at DESC LIMIT 10;

        """#)
    ]
}
