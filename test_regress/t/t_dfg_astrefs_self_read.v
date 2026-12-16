// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always_comb is not sensitive to what it writes (IEEE 1800-2023 9.2.2.2.1), but it
// re-runs when a variable it reads changes, including one computed from what it wrote

module t;

  // Test: the process reads nets computed from a variable it writes later
  function automatic logic [14:0] twice(input logic [14:0] v);
    // verilator no_inline_task
    return v * 15'd2;
  endfunction

  logic [14:0] a;
  // verilator lint_off UNOPTFLAT
  logic [14:0] y;
  logic [14:0] z;
  logic [14:0] q;
  wire [14:0] w = y + 15'd1;
  wire [7:0] v = y[10:3];
  // verilator lint_on UNOPTFLAT
  always_comb begin
    z = w ^ {7'd0, v};
    y = a;
    q = twice(z) ^ {v, 7'd0};
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a = 15'(m * 4597 + 11);
      #1;
      `checkh(y, a);
      `checkh(z, 15'(a + 15'd1) ^ {7'd0, a[10:3]});
      `checkh(q, 15'(2 * (15'(a + 15'd1) ^ {7'd0, a[10:3]})) ^ {a[10:3], 7'd0});
    end
  end

  // Test: the process reads nets computed from a variable it wrote before, but its result
  // depends on how many times it runs, as it calls a method that keeps state
  class Counter;
    logic [7:0] s;
    function logic [7:0] step(input logic reset, input logic [1:0] hint);
      if (reset) s = 0;
      else if (s < 8'd8 && (hint != 2'd3 || s >= 8'd3)) s = s + 8'd1;
      return s;
    endfunction
  endclass

  Counter counter = new;
  logic en4;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y4;
  logic [7:0] b4;
  wire [1:0] early4 = (y4 < 8'd3) ? y4[1:0] : 2'd3;
  wire [7:0] late4 = (y4 * 8'd3) ^ 8'h59;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y4 = counter.step(!en4, early4);
    b4 = 8'(twice(15'(late4)));
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en4 = 0;
      #1;
      `checkh(y4, 8'd0);
      en4 = 1;
      #1;
      `checkh(y4, 8'd8);
      `checkh(b4, 8'(2 * ((8'd8 * 8'd3) ^ 8'h59)));
    end
  end

  // Test: the process reads a net computed from a variable it wrote before, but its result
  // depends on how many times it runs, as it reads that variable before writing it
  logic en;
  logic [7:0] limit;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y3;
  logic [7:0] z3;
  logic [7:0] q3;
  wire [7:0] w3 = (y3 * 8'd3) ^ 8'h59;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    if (!en) y3 = 0;
    else if (y3 < limit) y3 = y3 + 8'd1;
    else y3 = y3;
    z3 = w3;
    q3 = 8'(twice(15'(z3)));
  end

  initial begin
    for (int m = 1; m <= 8; ++m) begin
      en = 0;
      limit = 8'(m + 2);
      #1;
      `checkh(y3, 8'd0);
      en = 1;
      #1;
      `checkh(y3, limit);
      `checkh(z3, (limit * 8'd3) ^ 8'h59);
      `checkh(q3, 8'(2 * ((limit * 8'd3) ^ 8'h59)));
    end
  end

  // Test: the process reads nets computed from a variable it wrote before, and its result
  // does not depend on how many times it runs, as what it calls keeps no state
  import "DPI-C" pure function int dpi_twice(input int x);
  function automatic logic [14:0] mix(input logic [14:0] v, input int n);
    if (n == 0) return v;
    if (v == 15'h7fff) $display("never");
    return mix(v ^ 15'h1234, n - 1);
  endfunction
  logic [14:0] a5;
  logic [14:0] y5;
  logic [14:0] z5;
  logic [14:0] q5;
  logic [14:0] s5;
  wire [14:0] w5 = y5 + 15'd3;
  always_comb begin
    y5 = a5;
    z5 = w5;
    q5 = mix(z5, 2) ^ (z5[0] ? 15'(z5 * 15'd5) : 15'(dpi_twice(32'(z5))));
    s5 = 0;
    for (int i = 0; i < 4; ++i) s5 = s5 + (z5 >> i);
    assert (z5 != 15'h7ffa);
    assert #0 (z5 != 15'h7fff)
    else $error("z5 %0d", z5);
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [14:0] expected;
      a5 = 15'(m * 4597 + 11);
      #1;
      `checkh(z5, 15'(a5 + 15'd3));
      expected = z5[0] ? 15'(z5 * 15'd5) : 15'(z5 * 15'd2);
      `checkh(q5, z5 ^ expected);
      `checkh(s5, 15'(z5 + (z5 >> 1) + (z5 >> 2) + (z5 >> 3)));
    end
  end

  // Test: the process reads a net computed from a variable it wrote before, but its result
  // depends on how many times it runs, as it calls a DPI import that keeps state
  import "DPI-C" function int dpi_step(input int reset);
  logic en6;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y6;
  logic [7:0] z6;
  wire [7:0] w6 = y6 ^ 8'h5a;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y6 = 8'(dpi_step(32'(!en6)));
    z6 = w6;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en6 = 0;
      #1;
      `checkh(y6, 8'd0);
      en6 = 1;
      #1;
      `checkh(y6, 8'd7);
      `checkh(z6, 8'd7 ^ 8'h5a);
    end
  end

  // Test: as above, but it calls a method reading what the process writes, before it does
  logic en11;
  logic [7:0] limit11;
  // verilator lint_off UNOPTFLAT
  logic [7:0] g11;
  logic [7:0] z11;
  wire [7:0] w11 = (g11 * 8'd3) ^ 8'h59;
  // verilator lint_on UNOPTFLAT
  class Reader;
    function logic [7:0] get();
      return 8'(mix(15'(g11), 0));
    endfunction
  endclass

  Reader reader = new;
  always_comb begin
    if (!en11) g11 = 0;
    else if (reader.get() < limit11) g11 = reader.get() + 8'd1;
    else g11 = reader.get();
    z11 = w11;
  end

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      en11 = 0;
      limit11 = 8'(m + 3);
      #1;
      `checkh(g11, 8'd0);
      en11 = 1;
      #1;
      `checkh(g11, limit11);
      `checkh(z11, (limit11 * 8'd3) ^ 8'h59);
    end
  end

  // Test: as above, but it writes the member of an object it read before
  class Box;
    logic [7:0] s;
  endclass

  logic en8;
  logic [7:0] limit8;
  // verilator lint_off UNOPTFLAT
  Box box = new;
  logic [7:0] y8;
  logic [7:0] z8;
  wire [7:0] w8 = y8 ^ 8'h21;
  // verilator lint_on UNOPTFLAT
  always @* begin
    if (!en8) box.s = 0;
    else if (box.s < limit8) box.s = box.s + 8'd1;
    y8 = box.s;
    z8 = w8;
  end

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      en8 = 0;
      limit8 = 8'(m + 2);
      #1;
      `checkh(y8, 8'd0);
      en8 = 1;
      #1;
      `checkh(y8, limit8);
      `checkh(z8, limit8 ^ 8'h21);
    end
  end

  // Test: as above, but it calls a method that keeps state only through a recursion, while
  // other processes call the method it recurses from
  class Ping;
    logic [7:0] s;
    function logic [7:0] a(input int n, input logic reset);
      if (n > 0) void'(b(n - 1, reset));
      if (reset) s = 0;
      else if (s < 8'd5) s = s + 8'd1;
      return s;
    endfunction
    function logic [7:0] b(input int n, input logic reset);
      if (n > 0) return a(n - 1, reset);
      return 8'd0;
    endfunction
  endclass

  Ping ping0 = new;
  Ping ping1 = new;
  Ping ping2 = new;
  Ping ping3 = new;
  logic en12;
  logic en13;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y12;
  logic [7:0] z12;
  logic [7:0] y13;
  logic [7:0] z13;
  logic [7:0] y14;
  logic [7:0] z14;
  logic [7:0] y15;
  logic [7:0] z15;
  wire [7:0] k12 = 8'(en12) + 8'(en13);
  wire [7:0] w12 = y12 + k12;
  wire [7:0] w13 = y13 ^ k12;
  wire [7:0] w14 = y14 - k12;
  wire [7:0] w15 = y15 | k12;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y12 = ping0.a(1, !en12);
    z12 = w12;
  end
  always_comb begin
    y13 = ping1.b(1, !en13);
    z13 = w13;
  end
  always_comb begin
    y14 = ping2.b(1, !en13);
    z14 = w14;
  end
  always_comb begin
    y15 = ping3.a(1, !en12);
    z15 = w15;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en12 = 0;
      en13 = 0;
      #1;
      `checkh(y13, 8'd0);
      `checkh(y14, 8'd0);
      en12 = 1;
      en13 = 1;
      #1;
      `checkh(y12, 8'd5);
      `checkh(z12, 8'd7);
      `checkh(y13, 8'd5);
      `checkh(z13, 8'd7);
      `checkh(y14, 8'd5);
      `checkh(z14, 8'd3);
      `checkh(y15, 8'd5);
      `checkh(z15, 8'd7);
    end
  end

  // Test: as above, but it calls a virtual method that keeps state, directly or through a
  // function
  virtual class Stepper;
    pure virtual function logic [7:0] step(input logic reset);
  endclass
  class UpStepper extends Stepper;
    logic [7:0] s;
    virtual function logic [7:0] step(input logic reset);
      if (reset) s = 0;
      else if (s < 8'd6) s = s + 8'd1;
      return s;
    endfunction
  endclass

  UpStepper upStepper = new;
  Stepper stepper = upStepper;
  logic en9;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y9;
  logic [7:0] z9;
  wire [7:0] w9 = y9 + 8'd3;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y9 = stepper.step(!en9);
    z9 = w9;
  end
  class StepVia;
    static function logic [7:0] step(input Stepper stepper, input logic reset);
      return stepper.step(reset);
    endfunction
  endclass
  UpStepper upStepperVia = new;
  // verilator lint_off UNOPTFLAT
  logic [7:0] yv9;
  logic [7:0] zv9;
  wire [7:0] wv9 = yv9 + 8'd3;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    yv9 = StepVia::step(upStepperVia, !en9);
    zv9 = wv9;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en9 = 0;
      #1;
      `checkh(y9, 8'd0);
      en9 = 1;
      #1;
      `checkh(y9, 8'd6);
      `checkh(z9, 8'd9);
      `checkh(yv9, 8'd6);
      `checkh(zv9, 8'd9);
    end
  end

  // Test: as above, but it calls a method reading a member that another process writes from
  // what this process writes, and reads the net only to run again after that
  class Slot;
    logic [7:0] m;
    function void set(input logic [7:0] v);
      m = v;
    endfunction
    function logic [7:0] get();
      return m;
    endfunction
  endclass

  Slot slot16 = new;
  logic en16;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y16;
  logic [7:0] z16;
  wire [7:0] w16 = y16 ^ 8'hd5;
  // verilator lint_on UNOPTFLAT
  always_comb slot16.set(y16 < 8'd7 ? y16 + 8'd1 : y16);
  always_comb begin
    if (en16) y16 = slot16.get();
    else y16 = 0;
    z16 = w16;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en16 = 0;
      #1;
      `checkh(y16, 8'd0);
      en16 = 1;
      #1;
      `checkh(y16, 8'd7);
      `checkh(z16, 8'd7 ^ 8'hd5);
    end
  end

  // Test: as above, but it reads the member directly
  class Cell;
    logic [7:0] m;
    function void set(input logic [7:0] v);
      m = v;
    endfunction
  endclass

  Cell cell17 = new;
  logic en17;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y17;
  logic [7:0] z17;
  wire [7:0] w17 = y17 ^ 8'hd5;
  // verilator lint_on UNOPTFLAT
  always_comb cell17.set(y17 < 8'd7 ? y17 + 8'd1 : y17);
  always_comb begin
    if (en17) y17 = cell17.m;
    else y17 = 0;
    z17 = w17;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en17 = 0;
      #1;
      `checkh(y17, 8'd0);
      en17 = 1;
      #1;
      `checkh(y17, 8'd7);
      `checkh(z17, 8'd7 ^ 8'hd5);
    end
  end

  // Test: as above, but it calls a method reading a member that clocked logic writes, on the
  // edge that changes what the process reads
  class Reg;
    logic [7:0] m;
    function logic [7:0] get();
      return m;
    endfunction
  endclass

  Reg reg18 = new;
  logic clk18 = 0;
  logic [7:0] r18 = 0;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y18;
  logic [7:0] z18;
  wire [7:0] w18 = y18 ^ 8'h5a;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y18 = r18 + reg18.get();
    z18 = w18;
  end
  always @(posedge clk18) r18 <= r18 + 8'd1;
  always @(posedge clk18) reg18.m <= 8'((r18 + 8'd1) * 3);

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      clk18 = 1;
      #1;
      `checkh(y18, 8'(m * 4));
      `checkh(z18, 8'(m * 4) ^ 8'h5a);
      clk18 = 0;
      #1;
    end
  end

  // Test: as above, but it calls a method reading variables that processes write after
  // calling a task, or a virtual task, that waits for what this process writes
  logic [7:0] u19 = 0;
  logic [7:0] x19 = 0;
  class Probe;
    function logic [7:0] getU();
      return u19;
    endfunction
    function logic [7:0] getX();
      return x19;
    endfunction
  endclass

  Probe peek19 = new;
  logic [7:0] r19 = 0;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y19;
  logic [7:0] z19;
  wire [7:0] w19 = y19 ^ 8'h5a;
  logic [7:0] yx19;
  logic [7:0] zx19;
  wire [7:0] wx19 = yx19 ^ 8'h3c;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y19 = r19 + peek19.getU();
    z19 = w19;
  end
  always_comb begin
    yx19 = r19 + peek19.getX();
    zx19 = wx19;
  end
  class Await;
    static task change();
      changeOnce();
    endtask
    static task changeOnce();
      changeNow();
    endtask
    static task changeNow();
      @(y19);
    endtask
  endclass
  initial
    forever begin
      Await::change();
      u19 = r19 * 8'd3;
    end
  virtual class Waiter;
    pure virtual task await();
  endclass
  class ChangeWaiter extends Waiter;
    virtual task await();
      @(yx19);
    endtask
  endclass
  ChangeWaiter changeWaiter19 = new;
  Waiter waiter19 = changeWaiter19;
  initial
    forever begin
      waiter19.await();
      x19 = r19 * 8'd5;
    end

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      r19 = 8'(m);
      #1;
      `checkh(y19, 8'(m * 4));
      `checkh(z19, 8'(m * 4) ^ 8'h5a);
      `checkh(yx19, 8'(m * 6));
      `checkh(zx19, 8'(m * 6) ^ 8'h3c);
    end
  end

  // Test: as above, but another process writes the variable from what this process writes,
  // by calling a virtual method
  logic [7:0] v20 = 0;
  virtual class Sink;
    pure virtual function void put(input logic [7:0] v);
  endclass
  class VarSink extends Sink;
    virtual function void put(input logic [7:0] v);
      v20 = v;
    endfunction
  endclass
  class Peek;
    function logic [7:0] get();
      return v20;
    endfunction
  endclass

  VarSink varSink20 = new;
  Sink sink20 = varSink20;
  Peek peek20 = new;
  logic en20;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y20;
  logic [7:0] z20;
  wire [7:0] w20 = y20 ^ 8'h3c;
  // verilator lint_on UNOPTFLAT
  always_comb sink20.put(y20 < 8'd7 ? y20 + 8'd1 : y20);
  always_comb begin
    if (en20) y20 = peek20.get();
    else y20 = 0;
    z20 = w20;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en20 = 0;
      #1;
      `checkh(y20, 8'd0);
      en20 = 1;
      #1;
      `checkh(y20, 8'd7);
      `checkh(z20, 8'd7 ^ 8'h3c);
    end
  end

  // Test: as above, but a process waiting for what this process writes writes the variable
  // through a DPI export
  logic [7:0] v21 = 0;
  export "DPI-C" function dpi_set_v21;
  function void dpi_set_v21(input int v);
    v21 = 8'(v);
  endfunction
  import "DPI-C" context function void dpi_call_set_v21(input int v);
  class Tap;
    function logic [7:0] get();
      return v21;
    endfunction
  endclass

  Tap peek21 = new;
  logic [7:0] r21 = 0;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y21;
  logic [7:0] z21;
  wire [7:0] w21 = y21 ^ 8'h5a;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y21 = r21 + peek21.get();
    z21 = w21;
  end
  initial
    forever begin
      @(y21);
      dpi_call_set_v21(32'(r21) * 3);
    end

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      r21 = 8'(m);
      #1;
      `checkh(y21, 8'(m * 4));
      `checkh(z21, 8'(m * 4) ^ 8'h5a);
    end
  end

  // Test: the process reads a net computed from a variable it wrote before, and reads, through
  // class objects, only what no process writes while the simulation runs: a member written by
  // its constructor or by an initial procedure that does not wait, a variable written by such
  // a procedure, and a member read by a virtual method; it also calls a recursive function
  // and a queue method
  class Fixed;
    const logic [7:0] k;
    function new(input logic [7:0] v);
      k = v;
    endfunction
    function logic [7:0] get();
      return k;
    endfunction
    static function logic [7:0] sum(input int n);
      return n == 0 ? 8'd0 : 8'(n) + sum(n - 1);
    endfunction
  endclass
  virtual class Source;
    pure virtual function logic [7:0] get();
  endclass
  class FixedSource extends Source;
    logic [7:0] k = 8'd4;
    virtual function logic [7:0] get();
      return k;
    endfunction
  endclass
  class Crate;
    logic [7:0] m;
  endclass
  logic [7:0] v22;
  class View;
    function logic [7:0] get();
      return v22;
    endfunction
  endclass

  Fixed fixed22 = new(8'd5);
  FixedSource fixedSource22 = new;
  Source source22 = fixedSource22;
  Crate box22 = new;
  View peek22 = new;
  int q22[$];
  logic [7:0] a22;
  logic [7:0] y22;
  logic [7:0] z22;
  wire [7:0] w22 = y22 ^ 8'h66;
  always_comb begin
    y22 = a22 + fixed22.get() + box22.m + peek22.get() + source22.get() + Fixed::sum(1) +
        8'(q22.size());
    z22 = w22;
  end
  initial begin
    box22.m = Fixed::sum(3);
    v22 = Fixed::sum(2);
    q22 = {7, 8};
  end
  initial `checkh(source22.get(), 8'd4);

  initial begin
    for (int m = 0; m < 4; ++m) begin
      a22 = 8'(m * 37);
      #1;
      `checkh(y22, 8'(m * 37 + 21));
      `checkh(z22, 8'(m * 37 + 21) ^ 8'h66);
    end
  end

  // Test: the process reads a net computed from a variable it wrote before, and may loop
  // forever, which it does not here
  logic [14:0] a10;
  // verilator lint_off UNOPTFLAT
  logic [14:0] y10;
  logic [14:0] z10;
  wire [14:0] w10 = y10 + 15'd7;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y10 = a10;
    z10 = w10;
    // verilator lint_off INFINITELOOP
    if (y10 == 15'h7fff) forever z10 = z10 + 15'd1;
    // verilator lint_on INFINITELOOP
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      a10 = 15'(m * 3001 + 5);
      #1;
      `checkh(z10, 15'(a10 + 15'd7));
    end
  end

  // Test: the process reads a net in a loop, computed from a variable it does not write
  logic [7:0] d7[100];
  logic [7:0] e7;
  logic [7:0] acc7;
  logic [7:0] o7;
  wire [7:0] w7 = e7 ^ 8'h3c;
  always_comb begin
    acc7 = 0;
    for (int i = 0; i < 100; ++i) acc7 = acc7 + (d7[i] ^ w7);
    o7 = acc7;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      logic [7:0] expected;
      expected = 0;
      e7 = 8'(m * 91 + 5);
      for (int i = 0; i < 100; ++i) begin
        d7[i] = 8'(i * 7 + m);
        expected = expected + (8'(i * 7 + m) ^ 8'(e7 ^ 8'h3c));
      end
      #1;
      `checkh(o7, expected);
    end
  end

  // Test: an array with a whole-array default and an element override, read through a
  // chain of nets computed from its elements
  localparam int N = 70;
  logic [32:0] seed;
  logic [32:0] base;
  // verilator lint_off UNOPTFLAT
  wire [32:0] x[N+3:3];
  logic [32:0] u[N+3:3];
  // verilator lint_on UNOPTFLAT
  assign x[N+3] = base;
  always_comb begin
    u = x;
    u[N+3] = seed;
  end
  for (genvar k = N + 2; k >= 3; --k) begin : g_x
    assign x[k] = (u[k+1] ^ (33'h1000_007c3 + 33'(k))) + 33'd23;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [32:0] expected;
      seed = 33'h1abcd_ef12 + 33'(m * m * 23);
      base = ~seed;
      #1;
      expected = seed;
      for (int k = N + 3; k >= 3; --k) begin
        `checkh(u[k], expected);
        expected = (expected ^ (33'h1000_007c3 + 33'(k - 1))) + 33'd23;
      end
    end
  end

  // Test: as above, but each element is computed from an element written before it, so
  // only the overridden element is written after a read computed from it
  logic [32:0] seed2;
  logic [32:0] base2;
  // verilator lint_off UNOPTFLAT
  wire [32:0] x2[N:0];
  logic [32:0] u2[N:0];
  // verilator lint_on UNOPTFLAT
  assign x2[0] = base2;
  always_comb begin
    u2 = x2;
    u2[0] = seed2;
  end
  for (genvar k = 1; k <= N; ++k) begin : g_x2
    assign x2[k] = (u2[k-1] ^ (33'h1000_007c3 + 33'(k))) + 33'd23;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [32:0] expected;
      seed2 = 33'h0dcba_9876 + 33'(m * m * 29);
      base2 = ~seed2;
      #1;
      expected = seed2;
      for (int k = 0; k <= N; ++k) begin
        `checkh(u2[k], expected);
        expected = (expected ^ (33'h1000_007c3 + 33'(k + 1))) + 33'd23;
      end
    end
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
