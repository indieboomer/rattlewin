"""Expected exit codes of the speed kernels: each program exits with its checksum & 255."""
M = (1 << 64) - 1

def fib(n):
    a, b = 0, 1
    for _ in range(n):
        a, b = b, a + b
    return a

def sieve(n, rounds):
    flags = bytearray([1]) * (n + 1)
    flags[0] = flags[1] = 0
    i = 2
    while i * i <= n:
        if flags[i]:
            flags[i * i :: i] = bytearray(len(range(i * i, n + 1, i)))
        i += 1
    return rounds * sum(flags)

def collatz(limit):
    total = 0
    for n in range(1, limit):
        x = n
        while x != 1:
            x = x // 2 if x % 2 == 0 else 3 * x + 1
            total += 1
    return total

def xorshift(x):
    x ^= (x << 13) & M
    x ^= x >> 7
    x ^= (x << 17) & M
    return x

def heapsort_sum(size, rounds):
    total = 0
    for r in range(rounds):
        x = 0x9E3779B97F4A7C15 + r
        values = []
        for _ in range(size):
            x = xorshift(x)
            values.append(x)
        values.sort()
        for i, v in enumerate(values):
            total = (total + (v ^ i)) & M
    return total

def fnv(steps):
    h, x = 0xCBF29CE484222325, 0x9E3779B97F4A7C15
    for _ in range(steps):
        x = xorshift(x)
        for k in range(8):
            h ^= (x >> (8 * k)) & 0xFF
            h = (h * 0x100000001B3) & M
    return h

def matmul(n, rounds):
    # Every round computes the same product; its entries are exact small integers in f64.
    a = [[((i * j + i) & 7) for j in range(n)] for i in range(n)]
    b = [[((i + 2 * j) & 3) for j in range(n)] for i in range(n)]
    columns = list(zip(*b))
    product = [sum(x * y for x, y in zip(row, column)) for row in a for column in columns]
    total = 0
    for _ in range(rounds):
        for value in product:
            total = (total * 31 + value) & M
    return total ^ (total >> 29) ^ (total >> 47)

if __name__ == "__main__":
    import sys
    quick = "--quick" in sys.argv  # skips fnv, which takes minutes in Python
    results = {
        "empty": 0,
        "fib": fib(40),
        "sieve": sieve(2_000_000, 60),
        "collatz": collatz(2_000_000),
        "heapsort": heapsort_sum(1 << 18, 20),
        "fnv": None if quick else fnv(25_000_000),
        "matmul": matmul(192, 30),
    }
    for name, value in results.items():
        if value is not None:
            print(f"{name}={value & 255}  # checksum {value}")
