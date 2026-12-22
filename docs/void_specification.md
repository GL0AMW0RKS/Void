# Void Language Specification (Optimized)

## Design Principles
1. **Minimal**: Fewest symbols, no redundancy
2. **Beautiful**: Clean, consistent, visually pleasing
3. **Understandable**: Intuitive, follows natural thinking
4. **Memorable**: Simple rules, easy to remember
5. **Writable**: Minimal typing, IDE-friendly

## Core Syntax

### 1. Comments
```void
// Single-line comment
/* Multi-line comment */
```

### 2. Variables
```void
name = "Void"          // String
version = 1.0          // Float
count = 42             // Integer
active = true          // Boolean
data = null            // Null
```

### 3. Functions (Optimized)
Single format for consistency:
```void
// Named function
add(a, b) => a + b

// Multi-line function  
multiply(x, y) => {
    result = x * y
    return result
}

// Anonymous function
square = x => x * x
```

### 4. Control Flow (Simplified)
```void
// If-else (one clear way)
if score >= 90 {
    print("Excellent")
} else if score >= 75 {
    print("Good")
} else {
    print("Keep going")
}

// Ternary (kept for conciseness)
result = score >= 60 ? "Pass" : "Fail"

// While loop
i = 0
while i < 5 {
    print(i)
    i = i + 1
}

// For loop (range-based)
for i in 0..5 {
    print(i)
}

// Loop with count (from original)
loop 5 {
    print("Iteration", index)
}
```

### 5. Data Structures
```void
// Lists
items = [1, 2, 3, 4, 5]
items.append(6)
items.remove(2)

// Maps
user = {name: "Alice", age: 25}
user.city = "New York"

// Sets
unique = {1, 2, 3, 2, 1}  // Becomes {1, 2, 3}

// Tuples
point = (10, 20)
x, y = point
```

### 6. Pattern Matching (New)
```void
match value {
    case 0 => print("Zero")
    case 1..10 => print("Small")
    case str: String => print("String:", str)
    case (x, y) => print("Point:", x, y)
    case _ => print("Other")
}
```

## Advanced Features

### 7. Concurrency (Go-inspired)
```void
// Goroutine-like
go {
    print("Running in background")
}

// Channels
ch = chan()          // Unbuffered channel
ch = chan(10)        // Buffered channel (size 10)

ch <- "message"      // Send
msg = <-ch           // Receive

// Select
select {
    case msg = <-ch1 => print("From ch1:", msg)
    case msg = <-ch2 => print("From ch2:", msg)
    case timeout(1000) => print("Timeout")
}
```

### 8. Error Handling (Rust-inspired)
```void
// Result type
readFile(path) => Result<String, Error>

// Pattern matching for errors
result = readFile("data.txt")
match result {
    case ok: String => print("Content:", ok)
    case err: Error => print("Error:", err.message)
}

// Try operator (simplified)
content = readFile("data.txt")?  // Returns on error
```

### 9. Async/Await
```void
// Async function
fetchData(url) => async {
    response = await http.get(url)
    return response.text()
}

// Usage
data = await fetchData("https://api.example.com")
```

### 10. Generics
```void
// Generic function
identity<T>(value: T) => T

// Generic struct
Box<T> {
    value: T
}

// Usage
intBox = Box(42)
strBox = Box("Hello")
```

### 11. Extensions (Kotlin-inspired)
```void
// Add method to existing type
extension String {
    shout() => this.toUpperCase() + "!"
}

// Usage
"hello".shout()  // "HELLO!"
```

## UI Development (Optimized)

### 12. Web Components
```void
// Component definition (simplified)
Counter = {
    count = 0
    
    view => {
        <div>
            Count: {count}
            <button onClick={count = count + 1}>+</button>
            <button onClick={count = count - 1}>-</button>
        </div>
    }
}

// Usage
mount(Counter, "#app")
```

### 13. Desktop UI (SwiftUI-inspired)
```void
// Window with declarative UI
app = Window("My App", 400, 300) {
    VStack {
        Text("Welcome to Void")
            .font(size: 24, weight: "bold")
        
        TextField("Enter text", text: $input)
        
        Button("Submit") {
            print("Submitted:", input)
        }
        .style(primary: true)
    }
    .padding(20)
}

app.run()
```

## Standard Library Syntax

### 14. HTTP Server
```void
server = HttpServer(8080)

server.get("/") => {
    return "Hello, World!"
}

server.post("/api/data") => {request =>
    data = request.json()
    return {status: "ok", data: data}
}

server.start()
```

### 15. Database
```void
db = Database("app.db")

// Query builder (fluent interface)
users = db.table("users")
    .where("age", ">", 18)
    .orderBy("name")
    .limit(10)
    .get()

// Raw SQL
db.execute("INSERT INTO users (name, age) VALUES (?, ?)", "Alice", 25)
```

### 16. File Operations
```void
// Read/write
content = read("file.txt")
write("output.txt", "Hello, Void!")

// Line operations
insertAt("file.txt", 2, "New line")
replaceLine("file.txt", 3, "Updated content")
deleteLine("file.txt", 5)
```

## System Programming

### 17. Direct Memory Access
```void
// Memory operations
addr = 0x00400000
value = mem.read(addr, 4)  // Read 4 bytes
mem.write(addr, 0x90)      // Write byte

// DLL calls (FFI)
user32 = DLL.load("user32.dll")
user32.MessageBox(0, "Hello", "Info", 0)
```

### 18. Process Management
```void
// Spawn process
process = spawn("ls", ["-la"])
output = process.output()

// System calls
pid = getpid()
memory = getMemoryUsage()
```

## Module System

### 19. Imports and Exports
```void
// Export from module.void
export add, multiply
export default Calculator

// Import in another file
import {add, multiply} from "./math.void"
import Calc from "./calculator.void"

// Import entire module
import * as math from "./math.void"
```

## Build and Run

### 20. Command Line
```powershell
# Run directly
void run app.void

# Compile to executable
void build app.void -o app.exe

# Check syntax
void check app.void
```

## Syntax Summary

### Key Improvements from Original:
1. **Consistent function syntax**: Always `=>` instead of mixed `=` and `{ }`
2. **Simplified control flow**: One clear way for each construct
3. **Pattern matching**: Unified `match` for all conditional logic
4. **Modern features**: Async/await, channels, generics, extensions
5. **Cleaner UI syntax**: More declarative, less boilerplate
6. **Fluent interfaces**: For database queries and other operations

### Removed Redundancy:
- Multiple ways to write if statements (now one clear way)
- Mixed function definition syntax (now unified)
- Complex component syntax (simplified)

### Added Modern Features:
- Pattern matching
- Concurrency primitives
- Error handling with Result type
- Async/await
- Generics
- Extensions
- Fluent APIs

## Implementation Strategy

This syntax will be implemented as:
1. **Core runtime**: Hand-written x64 assembly for basic operations
2. **Standard library**: Best language per component (Go for HTTP, Rust for database, etc.)
3. **Compiler**: Transpiles Void to C, then uses MSVC/GCC/Clang
4. **Final output**: Pure machine code EXE with no dependencies

The syntax is designed to be:
- Easy to parse and compile
- Fast to execute (direct machine code)
- Familiar to Python/Go/JavaScript developers
- Capable of expressing all modern programming concepts
