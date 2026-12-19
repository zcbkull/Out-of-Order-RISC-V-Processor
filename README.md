RISC-V Out-of-Order Processor

This repository contains the SystemVerilog RTL for our single-issue RV32IM processor. The processor uses explicit register renaming and out-of-order execution to keep independent instructions moving while others wait for operands or memory.

## How the Processor Works

1. **Fetch:** Instructions are read from the instruction cache and buffered in a fetch queue. Branch prediction selects the next address so fetching can continue before branches resolve.
2. **Decode and rename:** Instructions are decoded, and architectural registers are mapped to physical registers to remove false dependencies. Each instruction receives a reorder buffer entry and enters the appropriate reservation station.
3. **Issue and execute:** Ready instructions are selected for execution when their operands and functional units are available. Separate units handle integer arithmetic, branches, memory addresses, and multiplication/division.
4. **Writeback:** Results are broadcast on a common data bus, updating the physical register file, waking dependent instructions, and marking reorder buffer entries complete.
5. **Retire:** Completed instructions commit in program order. The committed register mapping is updated, and old physical registers are returned to the free list.

A load/store queue coordinates memory operations with the data cache. The instruction and data caches share access to DRAM through an arbiter and cacheline adapter. Branch mispredictions redirect fetching and trigger recovery to discard younger speculative work.

## Advanced Features

- **Gshare branch prediction:** Combines global branch history with the instruction address to predict conditional branches. A branch target buffer predicts destinations, and a return address stack predicts function returns.
- **Pipelined caches:** Shorten the cache critical path and support consecutive cache hits, helping sustain instruction delivery at a higher clock frequency.
- **Banked instruction cache:** Splits the 4 KB instruction cache into two banks to increase capacity while limiting the impact on access time.
- **Next-line instruction prefetching:** Fetches upcoming instruction cache lines ahead of demand to reduce fetch stalls.
- **Stride-based data prefetching:** Learns repeated address strides for individual load instructions and uses confidence tracking to request future cache lines.
- **Split load/store queues:** Allow ready loads to execute out of order while checking dependencies on older stores. Committed stores can remain buffered while waiting to reach the data cache.
- **Custom pipelined multiplier:** Divides multiplication across stages to improve timing and help achieve the final 400 MHz clock frequency.

