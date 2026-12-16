// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
`define check_within_30_percent(gotv,val) `check_range((gotv), (val) * 70 / 100, (val) * 130 / 100)
// verilog_format: on

module t;

  localparam int COUNT = 1000;

  int v;
  int counts[8];

  function int randfunc();
    int i;
    randcase
      0: i = 50;  // Never
      1: i = 100;
    endcase
    return i;
  endfunction

  class WeightCounter;
    int calls;
    virtual function int weight(int w);
      return w;
    endfunction
  endclass
  class CountingWeightCounter extends WeightCounter;
    virtual function int weight(int w);
      ++calls;
      return w;
    endfunction
  endclass
  function int handleweight(WeightCounter wc, int w);
    ++wc.calls;
    return w;
  endfunction

  function int identity(int value);
    return value;
  endfunction

  int weightCalls;
  function int weightfunc(int w);
    ++weightCalls;
    return w;
  endfunction

  function int randweightfunc();
    int i;
    randcase
      weightfunc(0): i = 50;  // Never
      weightfunc(1): i = 100;
    endcase
    return i;
  endfunction

  initial begin
    if (randfunc() != 100) $stop;

    // Each weight expression is evaluated once per execution (IEEE 1800-2023 18.16)
    weightCalls = 0;
    randcase
      weightfunc(1): ;
    endcase
    `checkd(weightCalls, 1);

    weightCalls = 0;
    v = randweightfunc();
    `checkd(v, 100);
    `checkd(weightCalls, 2);

    for (int i = 0; i < 8; ++i) counts[i] = 0;
    weightCalls = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        weightfunc(1): counts[0]++;
        3: counts[1]++;
        weightfunc(0): counts[2]++;  // Never
        weightfunc(i % 2 * 4): counts[3]++;
      endcase
    end
    `checkd(weightCalls, 3 * COUNT);
    `checkd(counts[2], 0);
    `check_within_30_percent(counts[0], (COUNT * 3 / 16));
    `check_within_30_percent(counts[1], (COUNT * 9 / 16));
    `check_within_30_percent(counts[3], (COUNT * 4 / 16));

    begin
      WeightCounter wc;
      wc = new;
      randcase
        handleweight(wc, 0): ;
        handleweight(wc, 1): ;
      endcase
      `checkd(wc.calls, 2);
    end

    begin
      CountingWeightCounter cwc;
      WeightCounter wc;
      cwc = new;
      wc = cwc;
      randcase
        wc.weight(2): ;
        wc.weight(1): ;
      endcase
      `checkd(cwc.calls, 2);
    end

    weightCalls = 0;
    randcase
      identity(weightfunc(1)): ;
    endcase
    `checkd(weightCalls, 1);

    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        1: counts[0]++;
        $urandom % 2: counts[1]++;
      endcase
    end
    `checkd(counts[0] + counts[1], COUNT);
    `check_within_30_percent(counts[0], (COUNT * 3 / 4));
    `check_within_30_percent(counts[1], (COUNT * 1 / 4));

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        0: ;  // Never
        0: counts[0]++;  // Never
        1: counts[1]++;
      endcase
    end
    `check_range(counts[0], 0, 0);
    `check_range(counts[1], COUNT, COUNT);

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        i - i: counts[0]++;  // Never
        i + i + 1: counts[1]++;
      endcase
    end
    `check_range(counts[0], 0, 0);
    `check_range(counts[1], COUNT, COUNT);

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        1: counts[0]++;  // Never
        4: counts[1]++;
      endcase
    end
    `check_within_30_percent(counts[0], (COUNT * 1 / 5));
    `check_within_30_percent(counts[1], (COUNT * 4 / 5));

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        2: counts[0]++;  // Never
        2: counts[1]++;  // Never
        1: counts[2]++;  // Never
        1: counts[3]++;  // Never
        1: counts[4]++;  // Never
        1: counts[5]++;  // Never
        1: counts[6]++;  // Never
        1: counts[7]++;  // Never
      endcase
    end
    `check_within_30_percent(counts[0], (COUNT * 2 / 10));
    `check_within_30_percent(counts[1], (COUNT * 2 / 10));
    `check_within_30_percent(counts[2], (COUNT * 1 / 10));
    `check_within_30_percent(counts[7], (COUNT * 1 / 10));

    //
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
