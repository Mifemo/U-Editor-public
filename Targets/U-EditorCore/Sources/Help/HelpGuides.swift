// Generated from Xcode-Markdown's Resources/*Syntax.md (syntax guides shown in Help ▸ Syntax Guides).
// swiftlint:disable file_length

enum HelpGuides {
    struct Guide: Identifiable, Hashable {
        let id: String
        let title: String
        let markdown: String
    }

    static let syntaxGuides: [Guide] = [
        Guide(id: "BasicSyntax", title: "Basic Syntax", markdown: ###"""
# BASIC / Turbo BASIC / Visual Basic Language Guide

BASIC (Beginner's All-purpose Symbolic Instruction Code) was designed in 1964 for ease of use. Variants such as **Turbo BASIC**, **QuickBASIC**, **GW-BASIC**, and modern **Visual Basic .NET** extended the language significantly.

---

## Classic BASIC (line-numbered)

```basic
10 PRINT "Hello, World!"
20 END
```

```basic
10 INPUT "Enter your name: ", N$
20 PRINT "Hello, "; N$; "!"
30 END
```

---

## Variables and Types

In classic BASIC:
- Names ending in `$` are **strings**: `NAME$`
- Names ending in `%` are **integers**: `COUNT%`
- Names ending in `!` are **single precision**: `X!`
- Names ending in `#` are **double precision**: `PI#`
- Plain names are single precision by default

```basic
10 LET A = 42
20 LET B$ = "Alice"
30 LET C% = 100
40 PRINT A, B$, C%
```

---

## Control Flow

### IF / THEN / ELSE

```basic
10 IF X > 0 THEN PRINT "positive" ELSE PRINT "not positive"
20 IF X = 0 THEN 50
30 PRINT "non-zero"
40 GOTO 60
50 PRINT "zero"
60 END
```

### FOR / NEXT Loop

```basic
10 FOR I = 1 TO 10
20   PRINT I
30 NEXT I
```

```basic
10 FOR I = 10 TO 1 STEP -1
20   PRINT I
30 NEXT I
```

### WHILE / WEND

```basic
10 WHILE X < 100
20   X = X * 2
30 WEND
```

### DO / LOOP (QuickBASIC / Visual Basic)

```basic
DO WHILE condition
    ' statements
LOOP

DO
    ' statements
LOOP UNTIL condition
```

---

## GOTO and GOSUB

```basic
10 GOTO 50
20 PRINT "skipped"
50 PRINT "jumped here"

100 GOSUB 200        ' call subroutine
110 PRINT "back"
120 END

200 PRINT "in subroutine"
210 RETURN
```

---

## I/O

```basic
INPUT "Value: ", X         ' prompt and read
PRINT "Result: "; X * 2    ' print to screen
PRINT USING "##.##"; pi    ' formatted output

' File I/O
OPEN "data.txt" FOR INPUT AS #1
LINE INPUT #1, S$
CLOSE #1

OPEN "out.txt" FOR OUTPUT AS #2
PRINT #2, "Hello, file!"
CLOSE #2
```

---

## Arrays

```basic
DIM A(10)           ' 1-D array of 10 elements (indices 0–10 or 1–10 by default)
DIM B(5, 5)         ' 2-D array
A(1) = 42
B(2, 3) = 3.14
```

---

## Subroutines and Functions (QuickBASIC / Visual Basic)

```basic
DECLARE SUB Greet(name AS STRING)
DECLARE FUNCTION Square%(n AS INTEGER)

SUB Greet(name AS STRING)
    PRINT "Hello, "; name; "!"
END SUB

FUNCTION Square%(n AS INTEGER)
    Square% = n * n
END FUNCTION

' Call
CALL Greet("Alice")
PRINT Square%(7)
```

---

## Visual Basic .NET (Modern VB)

Visual Basic .NET is a fully object-oriented language on the .NET platform, sharing the runtime with C#.

```vb
Imports System

Module Program
    Sub Main()
        Console.WriteLine("Hello, World!")
        Dim name As String = "Alice"
        Console.WriteLine($"Hello, {name}!")
    End Sub
End Module
```

### Classes

```vb
Public Class Person
    Public Property Name As String
    Public Property Age As Integer

    Public Sub New(name As String, age As Integer)
        Me.Name = name
        Me.Age  = age
    End Sub

    Public Function Greet() As String
        Return $"Hi, I'm {Name}!"
    End Function
End Class

Dim alice As New Person("Alice", 30)
Console.WriteLine(alice.Greet())
```

---

## String Operations

```basic
' Classic BASIC
A$ = "Hello"
B$ = " World"
PRINT A$ + B$                ' concatenation
PRINT LEN(A$)                ' length
PRINT LEFT$(A$, 3)           ' "Hel"
PRINT RIGHT$(A$, 2)          ' "lo"
PRINT MID$(A$, 2, 3)         ' "ell"
PRINT UCASE$(A$)             ' "HELLO"
PRINT INSTR(A$, "ll")        ' 3 (position of "ll")
```

---

## Math Functions

| Function | Description |
|----------|-------------|
| `ABS(x)` | Absolute value |
| `SQR(x)` | Square root |
| `INT(x)` | Floor (integer part) |
| `FIX(x)` | Truncate toward zero |
| `RND` | Random number 0.0–1.0 |
| `SIN(x)`, `COS(x)`, `TAN(x)` | Trigonometric |
| `ATN(x)` | Arctangent |
| `EXP(x)` | e^x |
| `LOG(x)` | Natural logarithm |
| `SGN(x)` | Sign: -1, 0, or 1 |
| `CINT(x)` | Round to nearest integer |

---

## Running BASIC Programs

| Environment | How to run |
|-------------|------------|
| **QB64** (modern QuickBASIC) | Install QB64, open `.bas`, press `F5` |
| **FreeBASIC** | `fbc file.bas && ./file` |
| **Vintage/DOS BASIC** | DOSBox + GWBASIC or BASICA |
| **Visual Basic .NET** | `dotnet run` (in a VB project folder) |
| **Yabasic** | `yabasic file.bas` |

> **Tip:** [QB64](https://www.qb64.org/) is a free, cross-platform QuickBASIC-compatible compiler that runs on macOS, Linux, and Windows.

---

## Comments

```basic
REM This is a comment (classic BASIC)
' This is also a comment (QuickBASIC and later)
```

"""###),
        Guide(id: "CSSSyntax", title: "CSS", markdown: #"""
# CSS Language Guide

CSS controls layout and styling for HTML documents.

## Core Syntax

```css
:root {
  --accent: #0ea5e9;
}

.button {
  background: var(--accent);
  color: white;
}
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include selector blocks, media queries, and variable templates.
- Syntax highlighting covers selectors, properties, values, comments, and at-rules.
- Inline diagnostics highlight likely delimiter mismatches.

"""#),
        Guide(id: "CSharpSyntax", title: "C#", markdown: #"""
# C# Language Guide

C# (pronounced *C-sharp*) is a modern, object-oriented, type-safe language developed by Microsoft as part of the .NET platform. It is widely used for desktop, web, cloud, game (Unity), and mobile (MAUI/Xamarin) development.

---

## Hello, World

```csharp
using System;

namespace MyApp
{
    class Program
    {
        static void Main(string[] args)
        {
            Console.WriteLine("Hello, World!");
        }
    }
}
```

---

## Variables and Types

| Type | Description | Example |
|------|-------------|---------|
| `int` | 32-bit integer | `int x = 42;` |
| `long` | 64-bit integer | `long big = 1_000_000L;` |
| `double` | 64-bit float | `double pi = 3.14159;` |
| `float` | 32-bit float | `float f = 1.5f;` |
| `decimal` | 128-bit fixed | `decimal m = 9.99m;` |
| `bool` | Boolean | `bool ok = true;` |
| `char` | Unicode char | `char c = 'A';` |
| `string` | Text | `string s = "hello";` |
| `var` | Inferred type | `var n = 10;` |
| `object` | Base of all types | `object o = 42;` |

```csharp
int age = 30;
string name = "Alice";
var greeting = $"Hello, {name}!";   // string interpolation
Console.WriteLine(greeting);
```

---

## Control Flow

```csharp
// if / else
if (x > 0)
    Console.WriteLine("positive");
else if (x < 0)
    Console.WriteLine("negative");
else
    Console.WriteLine("zero");

// switch expression (C# 8+)
string result = x switch
{
    > 0  => "positive",
    < 0  => "negative",
    _    => "zero"
};

// for
for (int i = 0; i < 10; i++)
    Console.Write(i + " ");

// foreach
foreach (var item in collection)
    Console.WriteLine(item);

// while / do-while
while (condition) { /* … */ }
do { /* … */ } while (condition);
```

---

## Classes and Objects

```csharp
public class Person
{
    // Properties (auto-implemented)
    public string Name { get; set; }
    public int    Age  { get; private set; }

    // Constructor
    public Person(string name, int age)
    {
        Name = name;
        Age  = age;
    }

    // Method
    public string Greet() => $"Hi, I'm {Name}!";

    // Override
    public override string ToString() => $"{Name} ({Age})";
}

var alice = new Person("Alice", 30);
Console.WriteLine(alice.Greet());
```

---

## Inheritance and Interfaces

```csharp
public interface IShape
{
    double Area();
}

public class Circle : IShape
{
    private double _radius;
    public Circle(double r) => _radius = r;
    public double Area() => Math.PI * _radius * _radius;
}

public class Square : IShape
{
    private double _side;
    public Square(double s) => _side = s;
    public double Area() => _side * _side;
}
```

---

## Collections

```csharp
using System.Collections.Generic;

// List<T>
var numbers = new List<int> { 1, 2, 3, 4, 5 };
numbers.Add(6);

// Dictionary<TKey, TValue>
var capitals = new Dictionary<string, string>
{
    ["France"] = "Paris",
    ["Japan"]  = "Tokyo"
};

// Array
int[] arr = { 10, 20, 30 };
```

---

## LINQ

```csharp
using System.Linq;

var nums = new[] { 1, 2, 3, 4, 5, 6, 7, 8 };

// Query syntax
var evens = from n in nums
            where n % 2 == 0
            orderby n descending
            select n;

// Method syntax (equivalent)
var evens2 = nums.Where(n => n % 2 == 0)
                 .OrderByDescending(n => n);

// Aggregation
int sum = nums.Sum();
double avg = nums.Average();
```

---

## Async / Await

```csharp
using System.Net.Http;
using System.Threading.Tasks;

static async Task<string> FetchAsync(string url)
{
    using var client = new HttpClient();
    return await client.GetStringAsync(url);
}

// Calling async code
var html = await FetchAsync("https://example.com");
```

---

## Exception Handling

```csharp
try
{
    int result = int.Parse("abc");
}
catch (FormatException ex)
{
    Console.Error.WriteLine($"Parse error: {ex.Message}");
}
catch (Exception ex)
{
    Console.Error.WriteLine($"Unexpected: {ex}");
}
finally
{
    Console.WriteLine("Cleanup.");
}
```

---

## Attributes

```csharp
[Obsolete("Use NewMethod() instead.")]
public void OldMethod() { }

[Serializable]
public class Config { }

// Custom attribute
[AttributeUsage(AttributeTargets.Method)]
public class LogAttribute : Attribute { }
```

---

## Compiler and Running

| Tool | Command |
|------|---------|
| Build `.cs` (Mono) | `mcs MyFile.cs && mono MyFile.exe` |
| .NET SDK | `dotnet run` (inside a project folder) |
| Script runner | `dotnet-script MyFile.csx` |

> **Tip:** Install the [.NET SDK](https://dotnet.microsoft.com/download) to use `dotnet new console`, `dotnet build`, and `dotnet run`.

---

## Key Namespaces

| Namespace | Contents |
|-----------|----------|
| `System` | Console, Math, String, DateTime |
| `System.Collections.Generic` | List, Dictionary, Queue, Stack |
| `System.Linq` | Query operators |
| `System.IO` | File, Directory, Stream |
| `System.Net.Http` | HttpClient |
| `System.Text` | StringBuilder, Encoding |
| `System.Threading.Tasks` | Task, async/await |

"""#),
        Guide(id: "CSyntax", title: "C", markdown: #"""
# C / C++ Language Guide

C is the foundational systems programming language (Dennis Ritchie, 1972). C++ extends it with classes, templates, the STL, and modern features while retaining full C compatibility.

---

## Hello, World (C)

```c
#include <stdio.h>

int main(void) {
    printf("Hello, World!\n");
    return 0;
}
```

```
gcc -Wall -o hello hello.c && ./hello
```

## Hello, World (C++)

```cpp
#include <iostream>

int main() {
    std::cout << "Hello, World!" << std::endl;
    return 0;
}
```

```
g++ -std=c++17 -Wall -o hello hello.cpp && ./hello
```

---

## C Data Types

| Type | Description |
|------|-------------|
| `char` | 8-bit integer / character |
| `short` | 16-bit integer |
| `int` | 32-bit integer (usually) |
| `long` | 32 or 64-bit integer |
| `long long` | ≥64-bit integer |
| `float` | 32-bit float |
| `double` | 64-bit float |
| `long double` | Extended precision |
| `_Bool` / `bool` | Boolean (stdbool.h) |
| `size_t` | Unsigned type for sizes |
| `int32_t`, `uint64_t`… | Exact-width types (stdint.h) |

---

## C Control Flow

```c
// if / else
if (x > 0) {
    printf("positive\n");
} else if (x < 0) {
    printf("negative\n");
} else {
    printf("zero\n");
}

// switch
switch (ch) {
    case 'a': printf("a\n"); break;
    case 'b': printf("b\n"); break;
    default:  printf("other\n");
}

// for
for (int i = 0; i < 10; i++) printf("%d ", i);

// while / do-while
while (x < 100) x *= 2;
do { x /= 2; } while (x > 10);
```

---

## C Functions and Pointers

```c
// Function declaration
int add(int a, int b) { return a + b; }

// Pointer
int x = 42;
int *p = &x;    // p points to x
*p = 100;       // x is now 100

// Array and pointer arithmetic
int arr[5] = {1, 2, 3, 4, 5};
int *ptr = arr;           // ptr points to arr[0]
printf("%d\n", *(ptr+2)); // 3

// Function pointer
int (*op)(int, int) = add;
printf("%d\n", op(3, 4)); // 7
```

---

## C Memory Management

```c
#include <stdlib.h>
#include <string.h>

// malloc / calloc / realloc / free
int *arr = malloc(10 * sizeof(int));
if (!arr) { perror("malloc"); exit(1); }
memset(arr, 0, 10 * sizeof(int));

arr = realloc(arr, 20 * sizeof(int));
free(arr);
arr = NULL;   // prevent dangling pointer
```

---

## C Structs and Enums

```c
typedef struct {
    char name[64];
    int  age;
} Person;

typedef enum { RED, GREEN, BLUE } Color;

Person alice = {"Alice", 30};
printf("%s is %d\n", alice.name, alice.age);
```

---

## C++ Classes

```cpp
class Person {
public:
    std::string name;
    int age;

    Person(std::string n, int a) : name(std::move(n)), age(a) {}

    std::string greet() const {
        return "Hi, I'm " + name + "!";
    }
};

Person alice{"Alice", 30};
std::cout << alice.greet() << "\n";
```

---

## C++ Inheritance and Polymorphism

```cpp
class Shape {
public:
    virtual double area() const = 0;   // pure virtual
    virtual ~Shape() = default;
};

class Circle : public Shape {
    double radius;
public:
    explicit Circle(double r) : radius(r) {}
    double area() const override { return M_PI * radius * radius; }
};
```

---

## C++ STL

```cpp
#include <vector>
#include <map>
#include <string>
#include <algorithm>
#include <numeric>

std::vector<int> v = {5, 3, 1, 4, 2};
std::sort(v.begin(), v.end());
int sum = std::accumulate(v.begin(), v.end(), 0);

std::map<std::string, int> scores;
scores["Alice"] = 95;
scores["Bob"]   = 87;

for (const auto& [name, score] : scores) {
    std::cout << name << ": " << score << "\n";
}

// Lambda
auto evens = std::vector<int>{};
std::copy_if(v.begin(), v.end(), std::back_inserter(evens),
             [](int n) { return n % 2 == 0; });
```

---

## C++ Smart Pointers

```cpp
#include <memory>

// unique_ptr — exclusive ownership
auto p = std::make_unique<Person>("Alice", 30);
std::cout << p->greet() << "\n";
// automatically freed when p goes out of scope

// shared_ptr — shared ownership
auto sp = std::make_shared<Circle>(5.0);
auto sp2 = sp;   // reference count = 2
```

---

## Compiler Flags

| Flag | Purpose |
|------|---------|
| `-Wall -Wextra` | Enable warnings |
| `-std=c++17` / `-std=c11` | Set language standard |
| `-O2` / `-O3` | Optimise |
| `-g` | Debug symbols |
| `-fsanitize=address` | AddressSanitizer |
| `-fsanitize=undefined` | UBSan |

> **Tip:** Use [CMake](https://cmake.org/) for larger projects. Create a `CMakeLists.txt`, then run `cmake -B build && cmake --build build`.

"""#),
        Guide(id: "FortranSyntax", title: "Fortran", markdown: #"""
# Fortran Language Guide

Fortran (Formula Translation) is the world's first high-level programming language, designed in 1957. It remains extremely popular in scientific computing, numerical analysis, climate modelling, and high-performance computing (HPC). Modern Fortran (Fortran 90/95/2003/2008/2018) is a powerful, expressive language with features for parallelism (OpenMP, Coarray), array programming, and modules.

---

## Hello, World

```fortran
program HelloWorld
  implicit none
  write(*,*) 'Hello, World!'
end program HelloWorld
```

Compile and run:
```
gfortran hello.f90 -o hello && ./hello
```

---

## Variables and Types

```fortran
program Types
  implicit none

  integer            :: i, j
  integer(kind=8)    :: big         ! 64-bit integer
  real               :: x           ! default real (~6 digits)
  real(kind=8)       :: y           ! double precision
  double precision   :: dp          ! equivalent to real(kind=8)
  complex            :: z
  logical            :: flag
  character(len=20)  :: name

  i    = 42
  y    = 3.14159265358979d0          ! 'd0' exponent = double
  flag = .true.
  name = 'Fortran'
  z    = cmplx(3.0, 4.0)

  print *, i, y, flag, trim(name)
end program Types
```

---

## Constants

```fortran
integer, parameter :: MAX_SIZE = 1000
real,    parameter :: PI = 3.14159265358979

! Kind parameters
integer, parameter :: dp = kind(1.0d0)
real(dp), parameter :: E = 2.71828182845905_dp
```

---

## Arithmetic

```fortran
! Integer division truncates
print *, 7 / 2        ! 3
print *, 7.0 / 2.0    ! 3.5
print *, mod(10, 3)   ! 1
print *, 2 ** 10      ! 1024  (exponentiation)
```

---

## Control Flow

```fortran
! if / then / else
if (x > 0.0) then
    print *, 'positive'
else if (x < 0.0) then
    print *, 'negative'
else
    print *, 'zero'
end if

! select case
select case (i)
    case (1)
        print *, 'one'
    case (2:5)
        print *, 'two to five'
    case default
        print *, 'other'
end select

! do loop
do i = 1, 10
    print *, i
end do

! do while
do while (x > 0.001)
    x = x / 2.0
end do

! exit and cycle (break / continue)
do i = 1, 100
    if (i == 50) exit
    if (mod(i, 2) == 0) cycle
    print *, i
end do
```

---

## Arrays

Fortran arrays are **1-indexed by default** and stored in **column-major** order.

```fortran
program Arrays
  implicit none
  integer :: a(5), i
  real    :: matrix(3, 3)
  real, allocatable :: dynamic(:)

  ! Initialisation
  a = [10, 20, 30, 40, 50]

  ! Array operations (whole-array)
  a = a * 2
  print *, sum(a), maxval(a), minloc(a)

  ! Allocatable
  allocate(dynamic(100))
  dynamic = 0.0
  deallocate(dynamic)

  ! 2-D
  matrix = 0.0
  matrix(2, 2) = 1.0
end program Arrays
```

---

## Subroutines and Functions

```fortran
! Subroutine (void procedure)
subroutine Greet(name)
  character(len=*), intent(in) :: name
  print *, 'Hello, ' // trim(name) // '!'
end subroutine Greet

! Function
function Square(n) result(res)
  integer, intent(in) :: n
  integer             :: res
  res = n * n
end function Square

! Calling
call Greet('Alice')
print *, Square(7)
```

---

## Modules

```fortran
module MathConstants
  implicit none
  real, parameter :: PI = 3.14159265358979
  real, parameter :: E  = 2.71828182845905
contains
  elemental function Degrees(rad) result(deg)
    real, intent(in) :: rad
    real             :: deg
    deg = rad * 180.0 / PI
  end function Degrees
end module MathConstants

program Main
  use MathConstants
  implicit none
  print *, Degrees(PI)   ! 180.0
end program Main
```

---

## I/O

```fortran
! Write to stdout
write(*, *) 'Value:', x          ! list-directed
write(*, '(A, F8.4)') 'Pi=', PI  ! formatted

! Read from stdin
read(*, *) x

! File I/O
open(unit=10, file='data.txt', status='old', action='read')
read(10, *) x
close(10)

open(unit=20, file='out.txt', status='replace', action='write')
write(20, '(F12.6)') result
close(20)
```

---

## Intrinsic Functions (selection)

| Function | Purpose |
|----------|---------|
| `abs(x)` | Absolute value |
| `sqrt(x)` | Square root |
| `exp(x)`, `log(x)` | Exponential / natural log |
| `sin(x)`, `cos(x)`, `tan(x)` | Trigonometric |
| `max(a,b)`, `min(a,b)` | Maximum / minimum |
| `mod(a,p)` | Remainder |
| `real(i)` | Convert to real |
| `int(x)` | Truncate to integer |
| `nint(x)` | Round to nearest integer |
| `trim(s)` | Remove trailing blanks |
| `len(s)`, `len_trim(s)` | String length |
| `sum(a)`, `product(a)` | Reduction |
| `matmul(A,B)` | Matrix multiplication |
| `transpose(A)` | Matrix transpose |
| `size(a)`, `shape(a)` | Array dimensions |

---

## Compiler and Tools

| Tool | Command |
|------|---------|
| Compile (fixed-form .f / .for) | `gfortran -ffixed-form file.f -o out` |
| Compile (free-form .f90) | `gfortran file.f90 -o out` |
| Optimise | `gfortran -O2 file.f90 -o out` |
| Enable warnings | `gfortran -Wall -Wextra file.f90 -o out` |
| OpenMP | `gfortran -fopenmp file.f90 -o out` |
| Intel Fortran | `ifort file.f90 -o out` |

> **Tip:** Use free-form source (`.f90` and later) for modern Fortran. Fixed-form (`.f`, `.for`) is the legacy format where columns 1–6 are reserved.

---

## Key Fortran Standards

| Standard | Year | Notable Additions |
|----------|------|-------------------|
| Fortran 77 | 1978 | ANSI standard, widely supported |
| Fortran 90 | 1991 | Free form, modules, allocatables, array syntax |
| Fortran 95 | 1997 | Elemental procedures, forall |
| Fortran 2003 | 2004 | OOP, C interop, IEEE arithmetic |
| Fortran 2008 | 2010 | Coarrays, submodules, concurrent |
| Fortran 2018 | 2018 | Enhanced parallelism, C interop improvements |

"""#),
        Guide(id: "GoSyntax", title: "Go", markdown: #"""
# Go Language Guide

Go (also called Golang) is an open-source, statically typed, compiled language developed by Google. It emphasises simplicity, fast compilation, built-in concurrency (goroutines), and a comprehensive standard library.

---

## Hello, World

```go
package main

import "fmt"

func main() {
    fmt.Println("Hello, World!")
}
```

Compile and run:
```
go run hello.go
# or build a binary:
go build -o hello hello.go && ./hello
```

---

## Variables and Types

```go
// var declaration
var x int = 42
var name string = "Alice"
var pi float64 = 3.14159

// Short declaration (:=) — infers type
y := 100
greeting := "Hello"

// Multiple assignment
a, b := 1, 2
a, b = b, a   // swap
```

### Built-in Types

| Type | Description |
|------|-------------|
| `bool` | Boolean |
| `int`, `int8`, `int16`, `int32`, `int64` | Signed integers |
| `uint`, `uint8`, `uint16`, `uint32`, `uint64` | Unsigned integers |
| `float32`, `float64` | Floating-point |
| `complex64`, `complex128` | Complex numbers |
| `string` | UTF-8 text (immutable byte sequence) |
| `byte` | Alias for `uint8` |
| `rune` | Alias for `int32` (Unicode code point) |
| `error` | Built-in error interface |

---

## Control Flow

```go
// if / else (no parentheses required)
if x > 0 {
    fmt.Println("positive")
} else if x < 0 {
    fmt.Println("negative")
} else {
    fmt.Println("zero")
}

// if with initialiser
if val, err := strconv.Atoi("42"); err == nil {
    fmt.Println(val)
}

// switch (no fall-through by default)
switch day {
case "Monday", "Tuesday":
    fmt.Println("weekday")
case "Saturday", "Sunday":
    fmt.Println("weekend")
default:
    fmt.Println("other")
}

// for (the only loop keyword)
for i := 0; i < 10; i++ {
    fmt.Print(i, " ")
}

// while-style
for x < 100 {
    x *= 2
}

// range over slice / map
for i, v := range nums {
    fmt.Println(i, v)
}
for k, v := range dict {
    fmt.Println(k, "->", v)
}
```

---

## Functions

```go
func add(a, b int) int {
    return a + b
}

// Multiple return values
func divide(a, b float64) (float64, error) {
    if b == 0 {
        return 0, fmt.Errorf("division by zero")
    }
    return a / b, nil
}

// Named return values
func minMax(a, b int) (min, max int) {
    if a < b {
        return a, b
    }
    return b, a
}

// Variadic
func sum(nums ...int) int {
    total := 0
    for _, n := range nums {
        total += n
    }
    return total
}

// First-class functions
apply := func(x int, f func(int) int) int { return f(x) }
```

---

## Structs and Methods

```go
type Person struct {
    Name string
    Age  int
}

// Value receiver
func (p Person) Greet() string {
    return fmt.Sprintf("Hi, I'm %s!", p.Name)
}

// Pointer receiver (can modify the struct)
func (p *Person) Birthday() {
    p.Age++
}

alice := Person{Name: "Alice", Age: 30}
fmt.Println(alice.Greet())
alice.Birthday()
```

---

## Interfaces

```go
type Shape interface {
    Area() float64
    Perimeter() float64
}

type Circle struct{ Radius float64 }

func (c Circle) Area() float64      { return math.Pi * c.Radius * c.Radius }
func (c Circle) Perimeter() float64 { return 2 * math.Pi * c.Radius }

// Any type that implements Area() and Perimeter() satisfies Shape.
var s Shape = Circle{Radius: 5}
fmt.Println(s.Area())
```

---

## Goroutines and Channels

```go
// Launch a goroutine with the go keyword
go func() {
    fmt.Println("running concurrently")
}()

// Channels for communication
ch := make(chan int)
go func() { ch <- 42 }()
val := <-ch

// Buffered channel
bch := make(chan string, 3)
bch <- "a"
bch <- "b"

// Select statement
select {
case msg := <-ch1:
    fmt.Println("ch1:", msg)
case msg := <-ch2:
    fmt.Println("ch2:", msg)
case <-time.After(1 * time.Second):
    fmt.Println("timeout")
}
```

---

## Error Handling

```go
// The idiomatic Go pattern: return (result, error)
f, err := os.Open("file.txt")
if err != nil {
    log.Fatal(err)
}
defer f.Close()

// Custom errors
type NotFoundError struct{ Name string }
func (e *NotFoundError) Error() string {
    return fmt.Sprintf("%s: not found", e.Name)
}

// Wrapping errors (Go 1.13+)
err = fmt.Errorf("open config: %w", err)
```

---

## Packages and Modules

```go
// go.mod (module file)
module example.com/myapp

go 1.21

require golang.org/x/text v0.14.0
```

```go
// Importing
import (
    "fmt"
    "math"
    "os"
    "strings"

    "golang.org/x/text/cases"
)
```

---

## Compiler and Tools

| Command | Purpose |
|---------|---------|
| `go run file.go` | Compile + run immediately |
| `go build` | Build binary |
| `go test ./...` | Run all tests |
| `go mod init mymod` | Initialise a module |
| `go mod tidy` | Sync dependencies |
| `go get package@version` | Add/update dependency |
| `go vet ./...` | Static analysis |
| `gofmt -w file.go` | Auto-format code |
| `golangci-lint run` | Lint (3rd-party) |

"""#),
        Guide(id: "HTMLSyntax", title: "HTML", markdown: #"""
# HTML Syntax Guide

MarkdownPreview natively reads `.html` and `.htm` files. When you open one, the built-in `HTMLParser` converts the HTML markup to Markdown so you can edit it in the standard source editor and export it to any supported format.

---

## How it works

1. **Open** any `.html` or `.htm` file from *File ▸ Open* or by dragging it onto the window.
2. The HTML is parsed and **converted to Markdown** automatically.
3. You can edit the resulting Markdown, preview it, and **export** to PDF, RTF, LaTeX, and more.

---

## Supported HTML Elements

### Headings

```html
<h1>Heading 1</h1>
<h2>Heading 2</h2>
<h3>Heading 3</h3>
<h4>Heading 4</h4>
<h5>Heading 5</h5>
<h6>Heading 6</h6>
```

→ Converted to `# Heading 1`, `## Heading 2`, … `###### Heading 6`.

---

### Paragraphs

```html
<p>This is a paragraph.</p>
<p>This is another paragraph.</p>
```

---

### Inline Formatting

```html
<strong>bold</strong>  or  <b>bold</b>
<em>italic</em>        or  <i>italic</i>
<del>strikethrough</del>
<code>inline code</code>
<a href="https://example.com">link text</a>
<img src="image.png" alt="alt text">
```

| HTML | Markdown output |
|------|-----------------|
| `<strong>` / `<b>` | `**bold**` |
| `<em>` / `<i>` | `*italic*` |
| `<del>` | `~~strikethrough~~` |
| `<code>` | `` `inline code` `` |
| `<a href="…">` | `[text](url)` |
| `<img src="…" alt="…">` | `![alt](src)` |

---

### Code Blocks

```html
<pre><code>
function hello() {
    console.log("Hello, World!");
}
</code></pre>
```

→ Converted to a fenced Markdown code block (` ``` `).

---

### Lists

**Unordered list:**
```html
<ul>
  <li>Apple</li>
  <li>Banana</li>
  <li>Cherry</li>
</ul>
```

→
```markdown
- Apple
- Banana
- Cherry
```

**Ordered list:**
```html
<ol>
  <li>First</li>
  <li>Second</li>
  <li>Third</li>
</ol>
```

→
```markdown
1. First
2. Second
3. Third
```

**Nested lists** are supported through recursion.

---

### Blockquotes

```html
<blockquote>
  <p>This is a quoted passage.</p>
</blockquote>
```

→ `> This is a quoted passage.`

---

### Tables

```html
<table>
  <thead>
    <tr><th>Name</th><th>Age</th></tr>
  </thead>
  <tbody>
    <tr><td>Alice</td><td>30</td></tr>
    <tr><td>Bob</td><td>25</td></tr>
  </tbody>
</table>
```

→ Converted to a GFM pipe table.

---

### Horizontal Rules

```html
<hr>
```

→ `---`

---

### Line Breaks

`<br>` is converted to two trailing spaces followed by a newline (Markdown hard line break).

---

## Limitations

- `<style>`, `<script>`, `<head>`, and other non-content tags are ignored.
- Complex CSS or JavaScript-dependent layouts are not preserved — only semantic content is converted.
- Inline styles are not converted to Markdown formatting.

"""#),
        Guide(id: "JSONSyntax", title: "JSON", markdown: #"""
# JSON Language Guide

JSON is a lightweight text format for structured data exchange.

## Core Syntax

```json
{
  "name": "Example",
  "enabled": true,
  "items": [1, 2, 3]
}
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include object, array, and key/value patterns.
- Inline diagnostics include JSON parse validation and delimiter mismatch checks.
- Use JSON for configuration and API payload samples in docs and projects.

"""#),
        Guide(id: "JavaScriptSyntax", title: "JavaScript", markdown: #"""
# JavaScript Language Guide

JavaScript is the language of the web and is also used for backend development with Node.js.

## Core Syntax

```javascript
function greet(name) {
  return `Hello, ${name}`;
}

console.log(greet("World"));
```

## IDE Tips in MarkdownPreview

- Use **Run** for `.js` and `.mjs` files (`node`).
- Snippet suggestions include function, async, condition, and loop templates.
- Inline diagnostics highlight likely delimiter mismatches.

"""#),
        Guide(id: "JavaSyntax", title: "Java", markdown: #"""
# Java Language Guide

Java is a class-based, object-oriented, platform-independent language. Programs compile to bytecode that runs on the Java Virtual Machine (JVM), making them portable across operating systems.

---

## Hello, World

```java
public class HelloWorld {
    public static void main(String[] args) {
        System.out.println("Hello, World!");
    }
}
```

Compile and run:
```
javac HelloWorld.java
java HelloWorld
```

---

## Variables and Types

### Primitive Types

| Type | Size | Description |
|------|------|-------------|
| `byte` | 8 bit | -128 to 127 |
| `short` | 16 bit | ±32 767 |
| `int` | 32 bit | ±2 147 483 647 |
| `long` | 64 bit | ±9.2 × 10^18 |
| `float` | 32 bit | ~6 significant digits |
| `double` | 64 bit | ~15 significant digits |
| `boolean` | — | `true` / `false` |
| `char` | 16 bit | Unicode character |

```java
int x = 42;
double pi = 3.14159;
boolean flag = true;
char grade = 'A';
long big = 1_000_000_000L;

// Reference types
String name = "Alice";
int[] arr = {1, 2, 3, 4, 5};
```

### Wrapper Classes

Every primitive has a wrapper: `Integer`, `Double`, `Boolean`, `Character`, etc.
Auto-boxing converts between them automatically.

---

## Control Flow

```java
// if / else
if (x > 0) {
    System.out.println("positive");
} else if (x < 0) {
    System.out.println("negative");
} else {
    System.out.println("zero");
}

// switch (traditional)
switch (day) {
    case "Monday": System.out.println("start"); break;
    case "Friday": System.out.println("TGIF");  break;
    default:       System.out.println("midweek");
}

// switch expression (Java 14+)
String msg = switch (day) {
    case "Saturday", "Sunday" -> "weekend";
    default -> "weekday";
};

// for
for (int i = 0; i < 10; i++) System.out.print(i + " ");

// enhanced for
for (int n : arr) System.out.println(n);

// while / do-while
while (x < 100) x *= 2;
do { x /= 2; } while (x > 10);
```

---

## Classes and Objects

```java
public class Person {
    // Fields
    private String name;
    private int age;

    // Constructor
    public Person(String name, int age) {
        this.name = name;
        this.age  = age;
    }

    // Getters and setters
    public String getName() { return name; }
    public int    getAge()  { return age;  }
    public void   setAge(int age) { this.age = age; }

    // Override toString
    @Override
    public String toString() {
        return name + " (" + age + ")";
    }
}

Person alice = new Person("Alice", 30);
System.out.println(alice);
```

---

## Inheritance and Interfaces

```java
public interface Shape {
    double area();
    default String describe() {
        return "Shape with area " + area();
    }
}

public class Circle implements Shape {
    private double radius;
    public Circle(double r) { this.radius = r; }
    @Override
    public double area() { return Math.PI * radius * radius; }
}

public class Square extends Object implements Shape {
    private double side;
    public Square(double s) { this.side = s; }
    @Override
    public double area() { return side * side; }
}
```

---

## Generics and Collections

```java
import java.util.*;

List<String> names = new ArrayList<>(List.of("Alice", "Bob", "Charlie"));
names.add("David");
names.remove("Bob");

Map<String, Integer> scores = new HashMap<>();
scores.put("Alice", 95);
scores.put("Bob", 87);
int aliceScore = scores.getOrDefault("Alice", 0);

Set<Integer> unique = new HashSet<>(Arrays.asList(1, 2, 2, 3, 3, 3));
```

---

## Streams and Lambdas (Java 8+)

```java
import java.util.stream.*;

List<Integer> numbers = List.of(1, 2, 3, 4, 5, 6, 7, 8);

// Filter, map, collect
List<Integer> evenSquares = numbers.stream()
    .filter(n -> n % 2 == 0)
    .map(n -> n * n)
    .collect(Collectors.toList());

// Reduce
int sum = numbers.stream().reduce(0, Integer::sum);

// forEach
names.forEach(System.out::println);
```

---

## Exception Handling

```java
try {
    int result = 10 / 0;
} catch (ArithmeticException e) {
    System.err.println("Math error: " + e.getMessage());
} catch (Exception e) {
    System.err.println("Unexpected: " + e);
} finally {
    System.out.println("Cleanup.");
}

// Custom exception
public class AppException extends RuntimeException {
    public AppException(String message) { super(message); }
}

// try-with-resources
try (BufferedReader reader = new BufferedReader(new FileReader("file.txt"))) {
    String line = reader.readLine();
    System.out.println(line);
}
```

---

## Compiler and Build Tools

| Tool | Command |
|------|---------|
| Compile one file | `javac MyFile.java` |
| Run | `java ClassName` |
| Run with classpath | `java -cp . ClassName` |
| Maven build | `mvn package` |
| Maven run | `mvn exec:java` |
| Gradle build | `./gradlew build` |
| Gradle run | `./gradlew run` |

> **Tip:** Use [Maven](https://maven.apache.org/) or [Gradle](https://gradle.org/) for multi-file projects, dependency management, and testing with JUnit.

"""#),
        Guide(id: "KotlinSyntax", title: "Kotlin", markdown: #"""
# Kotlin Language Guide

Kotlin is a modern, statically typed language that runs on the JVM (and compiles to JavaScript or native code). Developed by JetBrains, it is Google's preferred language for Android development and fully interoperable with Java.

---

## Hello, World

```kotlin
fun main() {
    println("Hello, World!")
}
```

Run:
```
kotlinc hello.kt -include-runtime -d hello.jar && java -jar hello.jar
# or with Gradle/IntelliJ IDEA
```

---

## Variables and Types

```kotlin
// val — immutable (read-only)
val name: String = "Alice"
val pi = 3.14159           // type inferred

// var — mutable
var age: Int = 30
age = 31

// String templates
println("Hello, $name! You are ${age * 12} months old.")

// Nullable types
var maybeInt: Int? = null
val len: Int = maybeInt?.toString()?.length ?: 0
```

### Built-in Types

| Type | Description |
|------|-------------|
| `Byte`, `Short`, `Int`, `Long` | Integers |
| `Float`, `Double` | Floating-point |
| `Boolean` | `true` / `false` |
| `Char` | Unicode character |
| `String` | Text |
| `Unit` | Equivalent to `void` |
| `Nothing` | Type of expressions that never return |
| `Any` | Root of the type hierarchy |

---

## Control Flow

```kotlin
// if (also an expression)
val max = if (a > b) a else b

// when (enhanced switch)
when (x) {
    1          -> println("one")
    2, 3       -> println("two or three")
    in 4..9    -> println("four to nine")
    is String  -> println("a string")
    else       -> println("other")
}

// for
for (i in 1..10) print("$i ")
for (i in 10 downTo 1 step 2) print("$i ")
for (item in list) println(item)

// while / do-while
while (x < 100) x *= 2
do { x /= 2 } while (x > 10)
```

---

## Functions

```kotlin
fun add(a: Int, b: Int): Int = a + b

// Default and named parameters
fun greet(name: String, greeting: String = "Hello"): String {
    return "$greeting, $name!"
}
greet("Bob")
greet("Bob", greeting = "Hi")

// Extension functions
fun String.isPalindrome(): Boolean = this == this.reversed()

println("racecar".isPalindrome())  // true

// Lambdas and higher-order functions
val square: (Int) -> Int = { n -> n * n }
val evens = (1..20).filter { it % 2 == 0 }
val doubled = evens.map { it * 2 }
val sum = evens.reduce { acc, n -> acc + n }
```

---

## Classes and Data Classes

```kotlin
class Person(val name: String, var age: Int) {
    fun greet(): String = "Hi, I'm $name!"
    override fun toString() = "$name ($age)"
}

// Data class — auto-generates equals, hashCode, copy, toString
data class Point(val x: Double, val y: Double)

val p1 = Point(1.0, 2.0)
val p2 = p1.copy(x = 3.0)

// Object (singleton)
object Config {
    val version = "1.0.0"
}
```

---

## Inheritance and Interfaces

```kotlin
open class Shape {
    open fun area(): Double = 0.0
}

class Circle(private val radius: Double) : Shape() {
    override fun area() = Math.PI * radius * radius
}

interface Drawable {
    fun draw()
    fun describe() = println("Drawable object")  // default impl
}
```

---

## Null Safety

```kotlin
val s: String? = null

// Safe call ?.
val len = s?.length         // null if s is null

// Elvis operator ?:
val len2 = s?.length ?: -1

// Not-null assertion !! (throws NullPointerException if null)
val len3 = s!!.length

// let block
s?.let { println(it.uppercase()) }
```

---

## Coroutines (async/await)

```kotlin
import kotlinx.coroutines.*

suspend fun fetchData(): String {
    delay(1000)   // non-blocking delay
    return "data"
}

fun main() = runBlocking {
    val result = async { fetchData() }
    println(result.await())
}
```

---

## Sealed Classes (discriminated unions)

```kotlin
sealed class Result<out T> {
    data class Success<T>(val value: T) : Result<T>()
    data class Failure(val error: Exception) : Result<Nothing>()
}

fun process(r: Result<Int>) = when (r) {
    is Result.Success -> println("Got: ${r.value}")
    is Result.Failure -> println("Error: ${r.error.message}")
}
```

---

## Build Tools

| Tool | Command |
|------|---------|
| Compile to JAR | `kotlinc file.kt -include-runtime -d out.jar` |
| Run JAR | `java -jar out.jar` |
| Gradle build | `./gradlew build` |
| Gradle run | `./gradlew run` |
| Gradle test | `./gradlew test` |

> **Tip:** Use [IntelliJ IDEA](https://www.jetbrains.com/idea/) or [Android Studio](https://developer.android.com/studio) for the best Kotlin development experience.

"""#),
        Guide(id: "LaTeXSyntax", title: "LaTeX", markdown: #"""
# LaTeX Syntax Guide

This guide covers the most important LaTeX constructs supported by MarkdownPreview's LaTeXParser, which converts LaTeX source to Markdown for preview and export.

> **Tip:** Because the preview is generated by parsing and rendering, use the **Refresh button** (↺) in the preview header to update the view after editing.

---

## Document Structure

```latex
\documentclass{article}

\title{My Document}
\author{Jane Doe}
\date{\today}

\begin{document}

\maketitle
\tableofcontents

% Body content here…

\end{document}
```

---

## Sectioning

```latex
\chapter{Chapter Title}          % Level 1
\section{Section Title}          % Level 2
\subsection{Subsection Title}    % Level 3
\subsubsection{Sub-subsection}   % Level 4
\paragraph{Paragraph Title}      % Level 5
\subparagraph{Sub-paragraph}     % Level 6
```

All heading commands appear in the **Outline sidebar**.  
Star variants (e.g. `\section*{...}`) are also supported.

---

## Text Formatting

```latex
\textbf{bold text}
\textit{italic text}
\emph{emphasised text}
\underline{underlined text}
\texttt{monospace / code}
\textsc{Small Caps}
\sout{strikethrough}          % requires \usepackage{ulem}
```

---

## Font Sizes

```latex
{\tiny tiny}  {\small small}  {\normalsize normal}
{\large large}  {\Large Large}  {\LARGE LARGE}
{\huge huge}  {\Huge Huge}
```

---

## Mathematics

Inline math:
```latex
The formula $E = mc^2$ is well known.
Also: \(a^2 + b^2 = c^2\)
```

Display math:
```latex
\[
  \int_{-\infty}^{\infty} e^{-x^2} \, dx = \sqrt{\pi}
\]

\begin{equation}
  F = ma
\end{equation}

\begin{align}
  y &= mx + b \\
  y &= ax^2 + bx + c
\end{align}
```

---

## Lists

**Itemize (unordered):**
```latex
\begin{itemize}
  \item First item
  \item Second item
    \begin{itemize}
      \item Nested item
    \end{itemize}
\end{itemize}
```

**Enumerate (ordered):**
```latex
\begin{enumerate}
  \item Step one
  \item Step two
\end{enumerate}
```

**Description list:**
```latex
\begin{description}
  \item[Term] Definition of the term.
  \item[Another] Its definition.
\end{description}
```

---

## Tables

```latex
\begin{tabular}{lcr}
  Left & Centre & Right \\
  \hline
  A    & B      & C     \\
  D    & E      & F     \\
\end{tabular}
```

---

## Figures and Images

```latex
\begin{figure}
  \includegraphics[width=0.8\linewidth]{path/to/image.png}
  \caption{Image caption}
\end{figure}
```

---

## Links

```latex
\href{https://example.com}{Link text}
\url{https://example.com}
```

---

## Footnotes

```latex
This sentence has a footnote.\footnote{Footnote text goes here.}
```

Footnotes appear as a numbered list at the bottom of the rendered output.

---

## Blockquotes / Abstract

```latex
\begin{abstract}
  This paper presents…
\end{abstract}

\begin{quote}
  A famous quotation.
\end{quote}
```

---

## Code / Verbatim

```latex
Inline: \texttt{int x = 42;}

Block:
\begin{verbatim}
def hello():
    print("Hello, world!")
\end{verbatim}
```

---

## Cross-References and Citations

```latex
\label{sec:intro}
See Section~\ref{sec:intro}.
See also \cite{knuth1984}.
```

---

## Colours

```latex
\textcolor{red}{red text}
\colorbox{yellow}{highlighted text}
```

---

## Page Breaks

```latex
\newpage
\pagebreak
```

---

## Comments

Lines starting with `%` are treated as comments and are stripped before rendering.

```latex
% This line is a comment and will not appear in the preview.
```

---

## Theorem Environments

```latex
\begin{theorem}
  For all integers $n$, $n^2 \geq 0$.
\end{theorem}

\begin{proof}
  Obvious.
\end{proof}
```

Supported: `theorem`, `lemma`, `corollary`, `proposition`, `definition`, `example`, `remark`, `proof`.

---

## Unicode and International Characters

MarkdownPreview supports full Unicode characters in Markdown content exported to LaTeX. The exporter can generate LaTeX files compatible with multiple compilation engines:

### Compilation Engines

**XeTeX (Recommended)** — Full Unicode support with system fonts
- Default mode for Markdown export
- Best for modern LaTeX workflows
- Supports all Unicode ranges including CJK (Chinese, Japanese, Korean)
- Use: `xelatex document.tex`

**LuaTeX** — Full Unicode support with Lua scripting
- Alternative modern engine with extended capabilities
- Full Unicode and system font support
- Use: `lualatex document.tex`

**pdfLaTeX** — Traditional, limited Unicode support
- More compatible with older LaTeX installations
- Limited to T1 font encoding (European characters)
- Use: `pdflatex document.tex`

### Examples

**Accented characters:**
```markdown
Café, naïve, résumé, piñata, Zürich
```

**Greek letters:**
```markdown
α, β, γ, δ, ε, π, ω, Δ, Σ, Ω
```

**Mathematical symbols:**
```markdown
∑, ∏, ∫, √, ∞, ≈, ≤, ≥, ≠, ∈, ⊂, ∪, ∩
```

**CJK characters:**
```markdown
中文, 日本語, 한국어, 한글
```

**Cyrillic:**
```markdown
Русский, Українська, Български
```

**Emoji and symbols:**
```markdown
✓, ✗, ★, ♦, ♪, ⚙, ⚡
```

> **Note:** Unicode characters are preserved as-is in the generated LaTeX file. Compilation success depends on your LaTeX engine and font configuration. For best results with diverse Unicode:
> - Use **XeTeX** or **LuaTeX** engines
> - Ensure system fonts supporting your script are installed
> - Include `\usepackage{fontspec}` and configure fonts as needed

"""#),
        Guide(id: "MarkdownSyntax", title: "Markdown", markdown: ##"""
# Markdown Syntax Guide

This guide covers the most important Markdown constructs supported by MarkdownPreview (GitHub-Flavoured Markdown + extensions).

---

## Headings

```markdown
# Heading 1
## Heading 2
### Heading 3
#### Heading 4
##### Heading 5
###### Heading 6
```

---

## Emphasis

```markdown
*italic* or _italic_
**bold** or __bold__
***bold italic*** or ___bold italic___
~~strikethrough~~
```

---

## Links and Images

```markdown
[Link text](https://example.com)
[Link with title](https://example.com "Title")

![Alt text](path/to/image.png)
![Alt with title](path/to/image.png "Title")
```

---

## Lists

**Unordered:**
```markdown
- Item one
- Item two
  - Nested item
```

**Ordered:**
```markdown
1. First item
2. Second item
3. Third item
```

**Task list:**
```markdown
- [x] Done
- [ ] Todo
```

---

## Code

Inline code: `` `code` ``

Fenced code block:
````markdown
```swift
let x = 42
print(x)
```
````

---

## Blockquotes

```markdown
> This is a blockquote.
> It can span multiple lines.
>
> > Nested blockquote.
```

---

## Tables (GFM)

```markdown
| Column 1 | Column 2 | Column 3 |
|:---------|:--------:|---------:|
| Left     | Centre   | Right    |
| Cell     | Cell     | Cell     |
```

---

## Horizontal Rule

```markdown
---
***
___
```

---

## Footnotes

```markdown
Here is a sentence with a footnote.[^1]

[^1]: This is the footnote text.
```

---

## Math (MathJax)

Inline math:
```markdown
The formula $E = mc^2$ is famous.
```

Display math:
```markdown
$$
\int_{-\infty}^{\infty} e^{-x^2} dx = \sqrt{\pi}
$$
```

---

## Admonitions

```markdown
> [!NOTE]
> This is a note.

> [!WARNING]
> This is a warning.

> [!TIP]
> This is a tip.
```

---

## Definition Lists

```markdown
Term
:   Definition of the term.

Another term
:   Its definition.
```

---

## Superscript / Subscript / Highlight

```markdown
H~2~O       (subscript)
x^2^         (superscript)
==highlight== (highlight)
```

---

## Emoji Shortcodes

```markdown
:rocket: :fire: :thumbsup:
```

---

## YAML Front Matter

```markdown
---
title: My Document
author: Jane Doe
date: 2024-01-01
---

Document body starts here.
```

---

## Escape Characters

Prefix any Markdown special character with `\` to display it literally:

```markdown
\*not italic\*
\# not a heading
```

"""##),
        Guide(id: "ObjectiveCCSyntax", title: "Objective-C", markdown: #"""
# Objective-C Language Guide

Objective-C is a general-purpose, object-oriented language built on top of C. It is the primary language used to develop software for macOS and iOS (before Swift) and remains widely used in older Cocoa and CocoaTouch codebases.

---

## Hello, World

```objectivec
#import <Foundation/Foundation.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        NSLog(@"Hello, World!");
    }
    return 0;
}
```

Compile and run:
```
clang -framework Foundation -lobjc hello.m -o hello && ./hello
```

---

## Data Types

| Type | Description |
|------|-------------|
| `int`, `long`, `float`, `double` | C primitives |
| `BOOL` | Boolean (`YES` / `NO`) |
| `id` | Pointer to any Objective-C object |
| `nil` | Null object pointer |
| `NULL` | Null C pointer |
| `Class` | Object representing a class |
| `SEL` | Method selector |
| `instancetype` | Inferred return type of initializers |

```objectivec
int x = 42;
BOOL flag = YES;
id obj = @"any object";
NSString *name = @"Alice";
NSNumber *num  = @3.14;
NSArray  *arr  = @[@1, @2, @3];
NSDictionary *dict = @{@"key": @"value"};
```

---

## Classes

### Declaration (@interface)

```objectivec
// Person.h
@interface Person : NSObject

@property (nonatomic, strong) NSString *name;
@property (nonatomic, assign) NSInteger age;

- (instancetype)initWithName:(NSString *)name age:(NSInteger)age;
- (NSString *)greet;

@end
```

### Implementation (@implementation)

```objectivec
// Person.m
#import "Person.h"

@implementation Person

- (instancetype)initWithName:(NSString *)name age:(NSInteger)age {
    self = [super init];
    if (self) {
        _name = name;
        _age  = age;
    }
    return self;
}

- (NSString *)greet {
    return [NSString stringWithFormat:@"Hi, I'm %@!", self.name];
}

@end
```

### Usage

```objectivec
Person *alice = [[Person alloc] initWithName:@"Alice" age:30];
NSLog(@"%@", [alice greet]);
```

---

## Message Syntax

Objective-C calls methods by *sending messages*:

```objectivec
[receiver message]
[receiver messageWithArg:arg]
[receiver label1:arg1 label2:arg2]

// Nested
NSString *upper = [[myString stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceCharacterSet]]
    uppercaseString];
```

---

## Protocols (Interfaces)

```objectivec
@protocol Drawable <NSObject>
- (void)draw;
@optional
- (CGSize)preferredSize;
@end

@interface Circle : NSObject <Drawable>
@end

@implementation Circle
- (void)draw { NSLog(@"Drawing a circle"); }
@end
```

---

## Categories (Extensions)

```objectivec
// NSString+Utilities.h
@interface NSString (Utilities)
- (BOOL)isPalindrome;
@end

// NSString+Utilities.m
@implementation NSString (Utilities)
- (BOOL)isPalindrome {
    NSString *rev = [[self componentsSeparatedByString:@""]
        reverseObjectEnumerator].allObjects componentsJoinedByString:@""];
    return [self isEqualToString:rev];
}
@end
```

---

## Memory Management (ARC)

With Automatic Reference Counting (ARC):

```objectivec
@property (nonatomic, strong) NSObject *owner;   // retained
@property (nonatomic, weak)   NSObject *delegate; // not retained
@property (nonatomic, copy)   NSString *name;    // copied
```

- Use `strong` for object ownership.
- Use `weak` for back-references (avoid retain cycles).
- Use `copy` for value-type objects like `NSString`.

---

## Control Flow

```objectivec
// if / else
if (x > 0) {
    NSLog(@"positive");
} else {
    NSLog(@"non-positive");
}

// switch (on integers or enum values)
switch (day) {
    case 1: NSLog(@"Monday"); break;
    default: NSLog(@"Other"); break;
}

// for
for (NSInteger i = 0; i < 10; i++) {
    NSLog(@"%ld", (long)i);
}

// fast enumeration
for (id item in array) {
    NSLog(@"%@", item);
}

// while
while (condition) { /* … */ }
```

---

## Blocks (Closures)

```objectivec
// Block variable
void (^greet)(NSString *) = ^(NSString *name) {
    NSLog(@"Hello, %@!", name);
};
greet(@"Bob");

// Block as parameter
[array enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
    NSLog(@"%lu: %@", (unsigned long)idx, obj);
}];

// Avoid retain cycles with __weak
__weak typeof(self) weakSelf = self;
dispatch_async(dispatch_get_main_queue(), ^{
    [weakSelf update];
});
```

---

## Exceptions and Error Handling

```objectivec
// NSError pattern (preferred)
NSError *error = nil;
BOOL success = [manager performAction:&error];
if (!success) {
    NSLog(@"Error: %@", error.localizedDescription);
}

// @try / @catch / @finally (rarely used outside framework internals)
@try {
    [obj riskyMethod];
} @catch (NSException *e) {
    NSLog(@"Caught: %@", e.reason);
} @finally {
    NSLog(@"Cleanup.");
}
```

---

## Common Foundation Classes

| Class | Purpose |
|-------|---------|
| `NSString` / `NSMutableString` | Text |
| `NSArray` / `NSMutableArray` | Ordered list |
| `NSDictionary` / `NSMutableDictionary` | Key-value map |
| `NSSet` / `NSMutableSet` | Unordered unique set |
| `NSNumber` | Boxed numeric value |
| `NSData` / `NSMutableData` | Raw bytes |
| `NSDate` | Point in time |
| `NSURL` | URL or file path |
| `NSFileManager` | File system operations |
| `NSNotificationCenter` | Publish/subscribe events |
| `NSTimer` | Delayed / periodic execution |
| `NSThread`, `NSOperationQueue` | Concurrency |

"""#),
        Guide(id: "PHPSyntax", title: "PHP", markdown: #"""
# PHP Language Guide

PHP (PHP: Hypertext Preprocessor) is a widely used server-side scripting language originally designed for web development. Modern PHP (8.x) is a full-featured, object-oriented language with strong typing, enums, fibers, and match expressions.

---

## Hello, World

```php
<?php
echo "Hello, World!\n";
```

Run from the command line:
```
php hello.php
```

Or start the built-in web server:
```
php -S localhost:8000
```

---

## Variables and Types

```php
// Variables start with $
$name   = "Alice";
$age    = 30;
$pi     = 3.14159;
$active = true;
$nothing = null;

// Type declarations (PHP 7+)
function add(int $a, int $b): int {
    return $a + $b;
}

// String interpolation inside double quotes
echo "Hello, $name! You are {$age} years old.\n";

// Heredoc
$text = <<<EOT
    Multi-line
    string here.
EOT;
```

### Types

| Type | Description |
|------|-------------|
| `int` | Integer |
| `float` | Double-precision float |
| `string` | Text |
| `bool` | `true` / `false` |
| `null` | Null |
| `array` | Ordered map |
| `object` | Object instance |
| `callable` | Function reference |
| `mixed` | Any type |

---

## Control Flow

```php
// if / elseif / else
if ($x > 0) {
    echo "positive";
} elseif ($x < 0) {
    echo "negative";
} else {
    echo "zero";
}

// match expression (PHP 8.0+)
$label = match($status) {
    200      => "OK",
    404      => "Not Found",
    500      => "Server Error",
    default  => "Unknown",
};

// switch
switch ($day) {
    case "Monday": echo "Start"; break;
    case "Friday": echo "TGIF";  break;
    default:       echo "Other";
}

// for / foreach / while
for ($i = 0; $i < 10; $i++) echo $i . " ";

foreach ($items as $item)          { echo $item; }
foreach ($assoc as $key => $value) { echo "$key: $value\n"; }

while ($x < 100) $x *= 2;
```

---

## Arrays

```php
// Indexed array
$fruits = ["apple", "banana", "cherry"];
$fruits[] = "date";   // append
echo $fruits[0];      // apple

// Associative array (hash map)
$person = [
    "name" => "Alice",
    "age"  => 30,
];
echo $person["name"];

// Useful functions
$len    = count($fruits);
$sorted = sort($fruits);      // in-place
$mapped = array_map(fn($f) => strtoupper($f), $fruits);
$evens  = array_filter([1,2,3,4,5], fn($n) => $n % 2 === 0);
$sum    = array_sum([1, 2, 3, 4, 5]);
```

---

## Functions

```php
function greet(string $name, string $greeting = "Hello"): string {
    return "$greeting, $name!";
}

// Arrow functions (PHP 7.4+)
$double = fn($n) => $n * 2;

// Variadic
function sum(int ...$nums): int {
    return array_sum($nums);
}

// Nullsafe operator (?->)
$city = $user?->getAddress()?->getCity();
```

---

## Object-Oriented PHP

```php
class Animal {
    public string $name;
    protected int $age;

    public function __construct(string $name, int $age) {
        $this->name = $name;
        $this->age  = $age;
    }

    public function speak(): string { return "..."; }

    public function __toString(): string {
        return "{$this->name} ({$this->age})";
    }
}

class Dog extends Animal {
    public function speak(): string { return "Woof!"; }
}

$rex = new Dog("Rex", 3);
echo $rex->speak() . "\n";
echo $rex . "\n";          // calls __toString
```

---

## Interfaces and Traits

```php
interface Drawable {
    public function draw(): void;
}

trait HasName {
    private string $name;
    public function getName(): string { return $this->name; }
}

class Icon implements Drawable {
    use HasName;

    public function __construct(string $name) {
        $this->name = $name;
    }

    public function draw(): void {
        echo "Drawing {$this->getName()}\n";
    }
}
```

---

## Enums (PHP 8.1+)

```php
enum Status {
    case Active;
    case Inactive;
    case Pending;
}

enum Color: string {
    case Red   = "red";
    case Green = "green";
    case Blue  = "blue";
}

$s = Status::Active;
$c = Color::from("red");
echo $c->value;   // red
```

---

## Error Handling

```php
try {
    if ($divisor === 0) throw new InvalidArgumentException("Division by zero");
    $result = $dividend / $divisor;
} catch (InvalidArgumentException $e) {
    echo "Argument error: " . $e->getMessage() . "\n";
} catch (Throwable $e) {
    echo "Error: " . $e->getMessage() . "\n";
} finally {
    echo "Done.\n";
}
```

---

## Composer and Tools

```
composer init                # create composer.json
composer require vendor/pkg  # install dependency
composer install             # install from composer.lock
composer update              # update dependencies
php artisan serve            # Laravel dev server
php bin/console              # Symfony CLI
```

> **Tip:** [Composer](https://getcomposer.org/) is the standard dependency manager for PHP. Use [Laravel](https://laravel.com/) or [Symfony](https://symfony.com/) for full-stack web apps.

"""#),
        Guide(id: "PascalSyntax", title: "Pascal", markdown: #"""
# Pascal / Turbo Pascal / Delphi Language Guide

Pascal is a structured, imperative programming language designed for teaching good programming practices. Turbo Pascal (Borland) and Delphi extended it with objects, units, exceptions, and a rich component library for Windows GUI development. Free Pascal (FPC) is the modern open-source implementation.

---

## Hello, World

```pascal
program HelloWorld;

begin
  WriteLn('Hello, World!');
end.
```

Compile and run (Free Pascal):
```
fpc hello.pas && ./hello
```

---

## Variables and Types

```pascal
program Variables;

var
  x    : Integer;
  pi   : Real;
  name : String;
  flag : Boolean;
  c    : Char;

begin
  x    := 42;
  pi   := 3.14159;
  name := 'Alice';
  flag := True;
  c    := 'A';
  WriteLn(x, ' ', pi:8:4, ' ', name, ' ', flag, ' ', c);
end.
```

### Built-in Types

| Type | Description |
|------|-------------|
| `Integer` | 32-bit signed integer |
| `LongInt` | 32-bit signed integer |
| `Int64` | 64-bit signed integer |
| `Byte` | 8-bit unsigned (0–255) |
| `Word` | 16-bit unsigned |
| `Real` | Floating-point |
| `Double` | 64-bit float |
| `Extended` | 80-bit float (x87) |
| `Boolean` | `True` / `False` |
| `Char` | Single character |
| `String` | Dynamic text (up to 255 chars by default) |
| `ShortString` | Fixed-length string |
| `AnsiString` | Heap-allocated string (Delphi/FPC) |

---

## Constants and Typed Constants

```pascal
const
  MaxSize = 100;
  Greeting = 'Hello';
  Pi = 3.14159265358979;

const
  Counter: Integer = 0;   { typed constant — can be modified }
```

---

## Control Flow

```pascal
{ if / else }
if x > 0 then
  WriteLn('positive')
else if x < 0 then
  WriteLn('negative')
else
  WriteLn('zero');

{ case }
case Day of
  1: WriteLn('Monday');
  2: WriteLn('Tuesday');
  6, 7: WriteLn('Weekend');
else
  WriteLn('Other');
end;

{ for }
for i := 1 to 10 do
  Write(i, ' ');

{ for downto }
for i := 10 downto 1 do
  Write(i, ' ');

{ while }
while i < 100 do
  i := i * 2;

{ repeat / until }
repeat
  Inc(i);
until i >= 10;
```

---

## Procedures and Functions

```pascal
procedure Greet(Name: String);
begin
  WriteLn('Hello, ', Name, '!');
end;

function Square(N: Integer): Integer;
begin
  Square := N * N;     { assign to function name = return }
  { or: Result := N * N; }
end;

{ call }
Greet('Bob');
WriteLn(Square(7));
```

### Variable Parameters

```pascal
procedure Swap(var A, B: Integer);
var Temp: Integer;
begin
  Temp := A;
  A := B;
  B := Temp;
end;
```

---

## Arrays

```pascal
var
  Numbers : array[1..5] of Integer;
  Matrix  : array[1..3, 1..3] of Real;

begin
  Numbers[1] := 10;
  Numbers[2] := 20;
  { dynamic array (FPC/Delphi) }
  var Dyn: array of Integer;
  SetLength(Dyn, 10);
  Dyn[0] := 42;
end;
```

---

## Records

```pascal
type
  TPoint = record
    X, Y: Real;
  end;

var
  P: TPoint;

begin
  P.X := 3.0;
  P.Y := 4.0;
  WriteLn(Sqrt(P.X * P.X + P.Y * P.Y));
end;
```

---

## Object-Oriented Pascal (Turbo Pascal / Delphi / FPC)

```pascal
type
  TAnimal = class
  private
    FName: String;
  public
    constructor Create(AName: String);
    procedure Speak; virtual; abstract;
    property Name: String read FName;
  end;

  TDog = class(TAnimal)
  public
    procedure Speak; override;
  end;

constructor TAnimal.Create(AName: String);
begin
  FName := AName;
end;

procedure TDog.Speak;
begin
  WriteLn(FName, ' says: Woof!');
end;

var D: TDog;
begin
  D := TDog.Create('Rex');
  D.Speak;
  D.Free;
end.
```

---

## Exception Handling (FPC / Delphi)

```pascal
try
  Result := Numerator div Denominator;
except
  on E: EDivByZero do
    WriteLn('Division by zero!');
  on E: Exception do
    WriteLn('Error: ', E.Message);
end;

{ finally }
try
  OpenFile;
finally
  CloseFile;
end;
```

---

## Units (Modules)

```pascal
unit MathUtils;

interface

function Factorial(N: Integer): Int64;

implementation

function Factorial(N: Integer): Int64;
begin
  if N <= 1 then Result := 1
  else Result := N * Factorial(N - 1);
end;

end.
```

Use with `uses MathUtils;` in the main program.

---

## Comments

```pascal
{ This is a block comment }
(* This is also a block comment *)
// This is a line comment (FPC/Delphi)
```

---

## Compiler and Tools

| Tool | Command |
|------|---------|
| Free Pascal Compiler | `fpc filename.pas` |
| Run after build | `./filename` |
| Cross-compile | `fpc -T<OS> -P<CPU> filename.pas` |
| Delphi (Windows) | IDE or `dcc32`/`dcc64` command line |

> **Free Pascal** supports Delphi-compatible syntax and targets macOS, Linux, Windows, and many more platforms.

"""#),
        Guide(id: "PythonSyntax", title: "Python", markdown: #"""
# Python Language Guide

Python is a high-level, dynamically typed language widely used for scripting, web backends, data science, and automation.

## Core Syntax

```python
def greet(name: str) -> str:
    return f"Hello, {name}"

if __name__ == "__main__":
    print(greet("World"))
```

## IDE Tips in MarkdownPreview

- Use **Run** for `.py` files (`python3`).
- Snippet suggestions include `def`, `class`, `if`, `for`, and main-entry templates.
- Inline diagnostics highlight unbalanced delimiters and quote/bracket issues.

"""#),
        Guide(id: "RTFSyntax", title: "RTF", markdown: #"""
# RTF Syntax Guide

MarkdownPreview natively reads `.rtf` files. When you open one, the built-in `RTFParser` converts the rich-text formatting to Markdown so you can edit it in the standard source editor and export it to any supported format.

---

## How it works

1. **Open** any `.rtf` file from *File ▸ Open* or by dragging it onto the window.
2. The RTF is parsed and **converted to Markdown** automatically via `NSAttributedString`.
3. You can edit the resulting Markdown, preview it, and **export** to PDF, HTML, LaTeX, and more.

---

## Supported RTF Formatting

### Text Styles

| RTF formatting | Markdown output |
|----------------|-----------------|
| **Bold** | `**bold**` |
| *Italic* | `*italic*` |
| ***Bold + Italic*** | `***bold italic***` |
| `Monospace / Courier` font | `` `inline code` `` |
| Hyperlink | `[link text](url)` |

---

### Paragraphs

Each RTF paragraph becomes a Markdown paragraph, separated by a blank line.

---

### Headings

RTF headings (styled with a heading paragraph style, e.g. *Heading 1* in Word or Pages) are converted to the corresponding Markdown heading level:

| RTF heading style | Markdown output |
|-------------------|-----------------|
| Heading 1 | `# Heading 1` |
| Heading 2 | `## Heading 2` |
| Heading 3 | `### Heading 3` |

---

### Hyperlinks

Links embedded in RTF (e.g. from Word or Pages) are extracted and written as Markdown links:

```markdown
[link text](https://example.com)
```

---

### Monospace / Code

Any text run using a monospace font (Courier, Courier New, Menlo, Monaco, etc.) is wrapped in backticks:

```markdown
`monospace text`
```

---

## Limitations

- Images embedded in RTF are not currently extracted.
- Tables in RTF are flattened to plain text.
- Complex multi-column layouts are linearised.
- RTF files require **macOS** (the parser uses `NSAttributedString`, which is AppKit-only).

---

## Tips

- If the converted Markdown looks unusual, open the original file in TextEdit or Pages to inspect its formatting before re-importing.
- Use *Export as RTF…* from the export menu to round-trip a Markdown document back to RTF.

"""#),
        Guide(id: "RubySyntax", title: "Ruby", markdown: ##"""
# Ruby Language Guide

Ruby is a dynamic, object-oriented, interpreted language known for elegant syntax and developer productivity. Rails, the web framework, is its most famous application.

---

## Hello, World

```ruby
puts "Hello, World!"
```

Run:
```
ruby hello.rb
```

---

## Variables and Types

```ruby
# Local variable (lowercase or underscore)
name = "Alice"
age  = 30
pi   = 3.14159

# Constant (uppercase)
MAX_SIZE = 100

# Global variable ($)
$global = "shared"

# Instance variable (@) — inside classes
@name = "Alice"

# Class variable (@@)
@@count = 0

# String interpolation
puts "Hello, #{name}! You are #{age} years old."

# Symbols (immutable identifiers)
status = :success
```

### Types

| Expression | Type |
|-----------|------|
| `42` | Integer |
| `3.14` | Float |
| `"hello"` | String |
| `:name` | Symbol |
| `true`, `false` | TrueClass / FalseClass |
| `nil` | NilClass |
| `[1, 2, 3]` | Array |
| `{a: 1, b: 2}` | Hash |

---

## Control Flow

```ruby
# if / elsif / else
if x > 0
  puts "positive"
elsif x < 0
  puts "negative"
else
  puts "zero"
end

# unless (inverted if)
unless logged_in?
  redirect_to login_path
end

# Inline modifiers
puts "big!" if x > 100
puts "zero" unless x != 0

# case / when
case day
when "Monday", "Tuesday"
  puts "early week"
when "Friday"
  puts "TGIF"
else
  puts "middle"
end

# Loops
10.times { |i| print "#{i} " }
1.upto(5) { |n| print "#{n} " }

for i in 1..5
  print "#{i} "
end

while x < 100
  x *= 2
end

loop do
  x += 1
  break if x >= 100
end

# Each (preferred iterator)
[1, 2, 3].each { |n| puts n }
```

---

## Methods

```ruby
def greet(name, greeting: "Hello")
  "#{greeting}, #{name}!"
end

puts greet("Alice")
puts greet("Bob", greeting: "Hi")

# Default + splat arguments
def sum(*numbers)
  numbers.reduce(0, :+)
end

# Blocks and yield
def repeat(n)
  n.times { yield }
end

repeat(3) { puts "Hello" }
```

---

## Classes and Modules

```ruby
class Animal
  attr_accessor :name, :age

  def initialize(name, age)
    @name = name
    @age  = age
  end

  def speak
    "..."
  end

  def to_s
    "#{name} (#{age})"
  end
end

class Dog < Animal
  def speak
    "Woof!"
  end
end

rex = Dog.new("Rex", 3)
puts rex.speak
puts rex
```

---

## Modules (Mixins)

```ruby
module Swimmable
  def swim
    puts "#{name} is swimming!"
  end
end

class Duck < Animal
  include Swimmable
end

donald = Duck.new("Donald", 5)
donald.swim
```

---

## Blocks, Procs, and Lambdas

```ruby
# Block (anonymous, attached to a method call)
[1, 2, 3].map { |n| n * 2 }

# Proc (reusable block)
double = Proc.new { |n| n * 2 }
puts double.call(5)

# Lambda (stricter argument checking)
square = lambda { |n| n ** 2 }
square = ->(n) { n ** 2 }    # shorthand
puts square.(4)

# Method reference
puts [1, 2, 3].map(&method(:puts))
```

---

## Enumerables

```ruby
numbers = [1, 2, 3, 4, 5, 6, 7, 8]

evens    = numbers.select  { |n| n.even? }
squares  = numbers.map     { |n| n ** 2 }
sum      = numbers.reduce  { |acc, n| acc + n }
any_big  = numbers.any?    { |n| n > 10 }
all_pos  = numbers.all?    { |n| n > 0 }
first3   = numbers.first(3)
sorted   = numbers.sort_by { |n| -n }
```

---

## Hashes

```ruby
person = { name: "Alice", age: 30, city: "Paris" }

puts person[:name]
person[:email] = "alice@example.com"
person.delete(:city)

person.each { |k, v| puts "#{k}: #{v}" }
person.map  { |k, v| [k, v.to_s] }.to_h
keys   = person.keys
values = person.values
```

---

## Exception Handling

```ruby
begin
  result = 10 / 0
rescue ZeroDivisionError => e
  puts "Error: #{e.message}"
rescue => e
  puts "Unexpected: #{e}"
ensure
  puts "Cleanup."
end

# Raising
raise ArgumentError, "must be positive" if n < 0

# Custom exception
class AppError < StandardError; end
```

---

## Gems and Bundler

```
gem install rails          # install a gem
bundle init                # create Gemfile
bundle add rspec           # add a dependency
bundle install             # install all gems
bundle exec ruby script.rb # run with bundle context
```

"""##),
        Guide(id: "RustSyntax", title: "Rust", markdown: #"""
# Rust Language Guide

Rust is a systems programming language focused on safety, performance, and concurrency. Its ownership system eliminates data races and memory bugs at compile time — no garbage collector needed.

---

## Hello, World

```rust
fn main() {
    println!("Hello, World!");
}
```

Compile and run:
```
rustc hello.rs -o hello && ./hello
# or via Cargo:
cargo run
```

---

## Variables and Types

```rust
// Immutable by default
let x: i32 = 42;
let name = "Alice";    // &str, type inferred

// Mutable
let mut counter = 0;
counter += 1;

// Constants
const MAX_SIZE: usize = 1000;

// Shadowing
let y = 5;
let y = y * 2;   // new binding named y
```

### Scalar Types

| Type | Description |
|------|-------------|
| `i8`, `i16`, `i32`, `i64`, `i128`, `isize` | Signed integers |
| `u8`, `u16`, `u32`, `u64`, `u128`, `usize` | Unsigned integers |
| `f32`, `f64` | Floating-point |
| `bool` | Boolean (`true` / `false`) |
| `char` | Unicode scalar (4 bytes) |

### Compound Types

```rust
// Tuple
let pair: (i32, f64) = (42, 3.14);
let (a, b) = pair;          // destructure
let first = pair.0;

// Array (fixed size, same type)
let arr: [i32; 5] = [1, 2, 3, 4, 5];
let zeros = [0; 100];       // 100 zeros

// Slice
let slice: &[i32] = &arr[1..3];
```

---

## Ownership

Rust's key concept: each value has exactly one *owner*; the value is dropped when the owner goes out of scope.

```rust
let s1 = String::from("hello");
let s2 = s1;          // s1 is MOVED into s2 — s1 is no longer valid

let s3 = s2.clone();  // deep copy; both s2 and s3 are valid
```

### Borrowing and References

```rust
fn length(s: &String) -> usize {
    s.len()    // borrows s, does not own it
}

let s = String::from("hello");
println!("{}", length(&s));  // s is still valid here

// Mutable reference (only one at a time)
fn push(s: &mut String) { s.push_str(", world"); }
let mut s = String::from("hello");
push(&mut s);
```

---

## Control Flow

```rust
// if / else
if x > 0 {
    println!("positive");
} else if x < 0 {
    println!("negative");
} else {
    println!("zero");
}

// if as expression
let abs = if x >= 0 { x } else { -x };

// loop
loop {
    counter += 1;
    if counter == 10 { break; }
}

// while
while x < 100 { x *= 2; }

// for
for i in 0..10 { print!("{} ", i); }
for elem in &arr { println!("{}", elem); }

// match (exhaustive)
match x {
    1          => println!("one"),
    2 | 3      => println!("two or three"),
    4..=9      => println!("four to nine"),
    _          => println!("other"),
}
```

---

## Structs and Enums

```rust
struct Person {
    name: String,
    age:  u32,
}

impl Person {
    // Associated function (constructor)
    fn new(name: &str, age: u32) -> Self {
        Person { name: name.to_string(), age }
    }

    fn greet(&self) -> String {
        format!("Hi, I'm {}!", self.name)
    }
}

// Enum with data
enum Shape {
    Circle(f64),
    Rectangle(f64, f64),
    Triangle { base: f64, height: f64 },
}

fn area(s: &Shape) -> f64 {
    match s {
        Shape::Circle(r)           => std::f64::consts::PI * r * r,
        Shape::Rectangle(w, h)    => w * h,
        Shape::Triangle { base, height } => 0.5 * base * height,
    }
}
```

---

## Option and Result

```rust
// Option<T> — a value that may or may not exist
let maybe: Option<i32> = Some(42);
let nothing: Option<i32> = None;

if let Some(n) = maybe {
    println!("{}", n);
}

let doubled = maybe.map(|n| n * 2);
let default = nothing.unwrap_or(0);

// Result<T, E> — success or failure
fn parse_int(s: &str) -> Result<i32, std::num::ParseIntError> {
    s.parse::<i32>()
}

match parse_int("42") {
    Ok(n)  => println!("parsed: {}", n),
    Err(e) => eprintln!("error: {}", e),
}

// The ? operator — propagate errors
fn read_num(s: &str) -> Result<i32, Box<dyn std::error::Error>> {
    let n = s.trim().parse::<i32>()?;
    Ok(n * 2)
}
```

---

## Traits

```rust
trait Greet {
    fn greet(&self) -> String;
    fn hello(&self) { println!("{}", self.greet()); }  // default impl
}

impl Greet for Person {
    fn greet(&self) -> String { format!("Hi, I'm {}!", self.name) }
}

// Trait bounds
fn print_greeting<T: Greet>(item: &T) {
    println!("{}", item.greet());
}

// impl Trait (shorthand)
fn make_greeter(name: &str) -> impl Greet { Person::new(name, 0) }
```

---

## Closures and Iterators

```rust
let double = |x| x * 2;
let evens: Vec<i32> = (1..=10).filter(|n| n % 2 == 0).collect();
let squares: Vec<i32> = evens.iter().map(|&n| n * n).collect();
let sum: i32 = squares.iter().sum();
```

---

## Cargo and Tools

| Command | Purpose |
|---------|---------|
| `cargo new myapp` | Create new project |
| `cargo build` | Build (debug) |
| `cargo build --release` | Optimised build |
| `cargo run` | Build + run |
| `cargo test` | Run tests |
| `cargo check` | Fast type-check (no binary) |
| `cargo clippy` | Linting |
| `cargo fmt` | Auto-format |
| `cargo doc --open` | Build + open documentation |
| `cargo add <crate>` | Add dependency (Cargo 1.62+) |

"""#),
        Guide(id: "SQLSyntax", title: "SQL", markdown: #"""
# SQL Language Guide

SQL is used to query and manage relational databases.

## Core Syntax

```sql
SELECT id, name
FROM users
WHERE active = 1
ORDER BY name;
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include `SELECT`, `INSERT`, `UPDATE`, `CREATE TABLE`, and `JOIN` templates.
- Syntax highlighting is applied via the generic code highlighter path.
- Inline diagnostics highlight likely delimiter mismatches.

"""#),
        Guide(id: "ShellSyntax", title: "Shell", markdown: #"""
# Shell Language Guide

Shell scripts automate command-line workflows in Bash/Zsh-compatible environments.

## Core Syntax

```bash
#!/usr/bin/env bash
set -euo pipefail

for arg in "$@"; do
  echo "$arg"
done
```

## IDE Tips in MarkdownPreview

- Use **Run** for `.sh`, `.bash`, and `.zsh` files.
- Snippet suggestions include `if`, `for`, `case`, and function templates.
- Inline diagnostics highlight likely delimiter and quote mismatches.

"""#),
        Guide(id: "SwiftSyntax", title: "Swift", markdown: #"""
# Swift Language Guide

Swift is a modern, safe, fast, expressive language developed by Apple for building apps on macOS, iOS, watchOS, tvOS, and more. It interoperates seamlessly with Objective-C.

---

## Hello, World

```swift
import Foundation

print("Hello, World!")
```

Run directly:
```
swift hello.swift
```

Or in a Swift package:
```
swift run
```

---

## Variables and Types

```swift
// Constants (let) and variables (var)
let name: String = "Alice"
var age: Int = 30

// Type inference
let pi = 3.14159          // Double
let flag = true           // Bool
var count = 0             // Int

// String interpolation
print("Hello, \(name)! You are \(age) years old.")
```

### Common Types

| Type | Description |
|------|-------------|
| `Int`, `Int8`, `Int16`, `Int32`, `Int64` | Signed integers |
| `UInt`, `UInt8`, `UInt16`, `UInt32`, `UInt64` | Unsigned integers |
| `Float`, `Double` | Floating-point |
| `Bool` | Boolean (`true` / `false`) |
| `Character` | Single character |
| `String` | Text |
| `[T]` | Array |
| `[K: V]` | Dictionary |
| `(T, U)` | Tuple |
| `T?` | Optional |

---

## Control Flow

```swift
// if / else
if age >= 18 {
    print("adult")
} else {
    print("minor")
}

// switch (exhaustive)
switch day {
case "Monday", "Tuesday", "Wednesday", "Thursday", "Friday":
    print("weekday")
case "Saturday", "Sunday":
    print("weekend")
default:
    print("unknown")
}

// Pattern matching in switch
switch value {
case 0:          print("zero")
case 1...5:      print("one to five")
case let n where n < 0: print("negative: \(n)")
default:         print("other")
}

// for-in
for i in 1...5 { print(i) }
for i in stride(from: 0, to: 10, by: 2) { print(i) }
for item in collection { print(item) }

// while / repeat-while
while x < 100 { x *= 2 }
repeat { x /= 2 } while x > 10
```

---

## Functions

```swift
func greet(name: String, greeting: String = "Hello") -> String {
    return "\(greeting), \(name)!"
}
greet(name: "Bob")
greet(name: "Bob", greeting: "Hi")

// Multiple return values (tuple)
func minMax(array: [Int]) -> (min: Int, max: Int) {
    return (array.min()!, array.max()!)
}

// Closures
let square = { (n: Int) -> Int in n * n }
let evens = (1...20).filter { $0 % 2 == 0 }
let doubled = evens.map { $0 * 2 }

// @discardableResult
@discardableResult
func increment(_ x: inout Int) -> Int {
    x += 1
    return x
}
```

---

## Classes and Structs

```swift
// Struct (value type)
struct Point {
    var x: Double
    var y: Double

    func distance(to other: Point) -> Double {
        sqrt((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y))
    }
}

// Class (reference type, supports inheritance)
class Animal {
    var name: String
    init(name: String) { self.name = name }
    func speak() -> String { "..." }
}

class Dog: Animal {
    override func speak() -> String { "Woof!" }
}

let rex = Dog(name: "Rex")
print(rex.speak())
```

---

## Protocols and Extensions

```swift
protocol Describable {
    var description: String { get }
    func describe()
}

extension Describable {
    func describe() { print(description) }  // default implementation
}

extension String {
    var isPalindrome: Bool {
        self == String(self.reversed())
    }
}
```

---

## Optionals

```swift
var maybeInt: Int? = 42

// Optional binding
if let n = maybeInt {
    print("Has value: \(n)")
}

// Guard
func process(_ n: Int?) {
    guard let value = n else { return }
    print(value * 2)
}

// Nil coalescing
let result = maybeInt ?? 0

// Optional chaining
let upperName = user?.name?.uppercased()

// Force unwrap (avoid unless certain)
let definitelyInt = maybeInt!
```

---

## Error Handling

```swift
enum AppError: Error {
    case notFound(String)
    case invalidInput
}

func loadFile(named name: String) throws -> String {
    guard name.hasSuffix(".txt") else { throw AppError.invalidInput }
    guard let content = try? String(contentsOfFile: name) else {
        throw AppError.notFound(name)
    }
    return content
}

do {
    let text = try loadFile(named: "data.txt")
    print(text)
} catch AppError.notFound(let name) {
    print("File not found: \(name)")
} catch {
    print("Error: \(error)")
}
```

---

## Concurrency (async/await — Swift 5.5+)

```swift
func fetchData(from url: URL) async throws -> Data {
    let (data, _) = try await URLSession.shared.data(from: url)
    return data
}

Task {
    do {
        let data = try await fetchData(from: URL(string: "https://example.com")!)
        print(data.count, "bytes")
    } catch {
        print(error)
    }
}
```

---

## Swift Package Manager

```
# Create a new executable package
swift package init --name MyApp --type executable
swift build
swift run
swift test
```

```swift
// Package.swift
import PackageDescription

let package = Package(
    name: "MyApp",
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.0.0"),
    ],
    targets: [
        .executableTarget(name: "MyApp", dependencies: ["ArgumentParser"]),
    ]
)
```

"""#),
        Guide(id: "TOMLSyntax", title: "TOML", markdown: #"""
# TOML Language Guide

TOML is a minimal configuration format used heavily by Rust, Python tooling, and build systems.

## Core Syntax

```toml
[package]
name = "example"
version = "1.0.0"
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include table, nested table, arrays, and scalar templates.
- Syntax highlighting is handled by the generic code highlighter.
- Inline diagnostics highlight likely delimiter mismatches.

"""#),
        Guide(id: "TypeScriptSyntax", title: "TypeScript", markdown: #"""
# TypeScript Language Guide

TypeScript extends JavaScript with static types for safer large-scale applications.

## Core Syntax

```typescript
interface User {
  id: number;
  name: string;
}

function greet(user: User): string {
  return `Hello, ${user.name}`;
}
```

## IDE Tips in MarkdownPreview

- Use **Run** for `.ts` / `.tsx` files (`npx ts-node`).
- Snippet suggestions include `interface`, `type`, `class`, and typed function templates.
- Inline diagnostics highlight likely delimiter mismatches.

"""#),
        Guide(id: "XMLSyntax", title: "XML", markdown: #"""
# XML Language Guide

XML is a structured markup format used by many document and configuration standards.

## Core Syntax

```xml
<?xml version="1.0" encoding="UTF-8"?>
<config>
  <item key="mode">debug</item>
</config>
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include tag, root document, comment, and CDATA templates.
- Inline diagnostics include XML parse validation and delimiter mismatch checks.
- HTML files share the same structured parse checks for basic tag-wellformedness issues.

"""#),
        Guide(id: "YAMLSyntax", title: "YAML", markdown: #"""
# YAML Language Guide

YAML is a human-readable configuration format used in CI, infrastructure, and app configs.

## Core Syntax

```yaml
name: sample
version: 1.0.0
services:
  api:
    enabled: true
```

## IDE Tips in MarkdownPreview

- Snippet suggestions include mapping, list, and anchor/merge templates.
- Inline diagnostics flag likely malformed non-comment lines and delimiter issues.
- Keep indentation consistent (spaces, not tabs) for reliable parsing.

"""#)
    ]
}
