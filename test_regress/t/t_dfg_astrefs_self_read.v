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
  logic [14:0] y10;
  logic [14:0] z10;
  wire [14:0] w10 = y10 + 15'd7;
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

  // Test: the process reads nets computed from a variable that it writes later in a branch, or
  // after reading them in a branch
  logic [7:0] a23;
  logic [7:0] b23;
  logic [1:0] s23;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y23;
  logic [7:0] y24;
  logic [7:0] y26;
  logic [7:0] y27;
  wire [7:0] w23 = y23 + 8'd1;
  wire [7:0] w24 = y24 + 8'd3;
  wire [7:0] w26 = y26 + 8'd7;
  wire [7:0] w27 = y27 + 8'd9;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z23;
  logic [7:0] z24;
  logic [7:0] z26;
  logic [7:0] z27;
  always_comb begin
    y23 = a23;
    z23 = 8'(twice(15'(w23)));
    if (s23[0]) y23 = b23;
  end
  always_comb begin
    y24 = a23;
    z24 = 8'd0;
    if (s23[0]) z24 = 8'(twice(15'(w24)));
    y24 = y24 ^ b23;
  end
  always_comb begin
    y26 = a23;
    z26 = 8'd0;
    if (s23[0]) begin
      if (s23[1]) z26 = 8'(twice(15'(w26)));
      y26 = b23;
    end
  end
  always_comb begin
    y27 = a23;
    z27 = 8'd0;
    case (s23)
      2'd0: y27 = ~a23;
      2'd1: z27 = 8'(twice(15'(w27)));
      default: ;
    endcase
    y27 = y27 + b23;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a23 = 8'(m * 41 + 9);
      b23 = 8'(m * 23 + 100);
      s23 = 2'(m);
      #1;
      `checkh(z23, 8'(2 * 8'((s23[0] ? b23 : a23) + 8'd1)));
      `checkh(z24, s23[0] ? 8'(2 * 8'((a23 ^ b23) + 8'd3)) : 8'd0);
      `checkh(z26, s23 == 2'd3 ? 8'(2 * 8'(b23 + 8'd7)) : 8'd0);
      `checkh(z27, s23 == 2'd1 ? 8'(2 * 8'(a23 + b23 + 8'd9)) : 8'd0);
    end
  end

  // Test: as above, but the process writes the variable after reading the net in one of many
  // case items, each of the others writing it too
  logic [7:0] a28;
  logic [7:0] b28;
  logic [4:0] c28;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y28;
  wire [7:0] w28 = y28 + 8'd11;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z28;
  always_comb begin
    y28 = a28;
    z28 = 8'd0;
    case (c28)
      5'd0: begin
        z28 = 8'(twice(15'(w28)));
        y28 = b28;
      end
      5'd1: y28 = b28 ^ 8'd1;
      5'd2: y28 = b28 ^ 8'd2;
      5'd3: y28 = b28 ^ 8'd3;
      5'd4: y28 = b28 ^ 8'd4;
      5'd5: y28 = b28 ^ 8'd5;
      5'd6: y28 = b28 ^ 8'd6;
      5'd7: y28 = b28 ^ 8'd7;
      5'd8: y28 = b28 ^ 8'd8;
      5'd9: y28 = b28 ^ 8'd9;
      5'd10: y28 = b28 ^ 8'd10;
      5'd11: y28 = b28 ^ 8'd11;
      5'd12: y28 = b28 ^ 8'd12;
      5'd13: y28 = b28 ^ 8'd13;
      5'd14: y28 = b28 ^ 8'd14;
      5'd15: y28 = b28 ^ 8'd15;
      5'd16: y28 = b28 ^ 8'd16;
      default: ;
    endcase
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a28 = 8'(m * 41 + 9);
      b28 = 8'(m * 23 + 100);
      c28 = m[0] ? 5'd0 : 5'(m * 3);
      #1;
      `checkh(z28, c28 == 5'd0 ? 8'(2 * 8'(b28 + 8'd11)) : 8'd0);
    end
  end

  // Test: as above, but the net is computed from many elements that the process writes
  logic [7:0] a30;
  logic [7:0] b30;
  // verilator lint_off UNOPTFLAT
  logic [7:0] v30[17];
  wire [7:0] w30 = v30[0] ^ v30[1] ^ v30[2] ^ v30[3] ^ v30[4] ^ v30[5] ^ v30[6] ^ v30[7] ^ v30[8]
      ^ v30[9] ^ v30[10] ^ v30[11] ^ v30[12] ^ v30[13] ^ v30[14] ^ v30[15] ^ v30[16];
  // verilator lint_on UNOPTFLAT
  logic [7:0] z30;
  always_comb begin
    for (int i = 0; i < 17; ++i) v30[i] = a30 + 8'(i);
    z30 = 8'(twice(15'(w30)));
    v30[16] = b30;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [7:0] expected;
      a30 = 8'(m * 19 + 2);
      b30 = 8'(m * 71 + 5);
      expected = b30;
      for (int i = 0; i < 16; ++i) expected = expected ^ 8'(a30 + 8'(i));
      #1;
      `checkh(z30, 8'(2 * expected));
    end
  end

  // Test: as above, but the process may loop forever, which it does not here, and its result
  // depends on how many times it runs, as it reads a variable before writing it
  logic en29;
  logic [7:0] limit29;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y29;
  logic [7:0] z29;
  wire [7:0] w29 = (y29 * 8'd5) ^ 8'h3c;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    if (!en29) y29 = 0;
    else if (y29 < limit29) y29 = y29 + 8'd1;
    else y29 = y29;
    z29 = w29;
    // verilator lint_off INFINITELOOP
    if (y29 == 8'hff) forever z29 = z29 + 8'd1;
    // verilator lint_on INFINITELOOP
  end

  initial begin
    for (int m = 1; m <= 4; ++m) begin
      en29 = 0;
      limit29 = 8'(m + 4);
      #1;
      `checkh(y29, 8'd0);
      en29 = 1;
      #1;
      `checkh(y29, limit29);
      `checkh(z29, (limit29 * 8'd5) ^ 8'h3c);
    end
  end

  // Test: as above, but the process writes an element at a variable index after reading a net
  // computed from an element at a constant index
  logic [7:0] a31;
  logic [7:0] b31;
  logic s31;
  // verilator lint_off UNOPTFLAT
  logic [7:0] u31[2];
  wire [7:0] w31 = u31[0] + 8'd1;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z31;
  always_comb begin
    u31[0] = a31;
    u31[1] = a31;
    z31 = 8'(twice(15'(w31)));
    u31[s31] = b31;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a31 = 8'(m * 13 + 1);
      b31 = 8'(m * 37 + 4);
      s31 = m[1];
      #1;
      `checkh(z31, 8'(2 * 8'((s31 ? a31 : b31) + 8'd1)));
    end
  end

  // Test: as above, but the process runs C code, which might keep state
  logic [7:0] a32;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y32;
  wire [7:0] w32 = y32 + 8'd2;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z32;
  always_comb begin
    y32 = a32;
    z32 = 8'(twice(15'(w32)));
    $c("/* keeps no state */;");
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a32 = 8'(m * 17 + 3);
      #1;
      `checkh(z32, 8'(2 * 8'(a32 + 8'd2)));
    end
  end

  // Test: the result of the process depends on how many times it runs, so the read of an
  // expression after the last write of what it reads still uses a temporary. Each process reads
  // a variable that not every path writes before, then writes it, in each of these ways:
  // after an 'if' without 'else', after a loop, after a block left early, in a loop writing it
  // only in later iterations, and in a branch exclusive with a write, then after the 'if'.
  logic [7:0] a33;
  logic [7:0] b33;
  logic c33;
  int n33 = 2;
  // verilator lint_off UNOPTFLAT
  logic [7:0] u33;
  logic [7:0] u34;
  logic [7:0] u35;
  logic [7:0] u36;
  logic [7:0] u37;
  logic [7:0] v38;
  wire [7:0] x33 = u33 + 8'd1;
  wire [7:0] x34 = u34 + 8'd1;
  wire [7:0] x35 = u35 + 8'd1;
  wire [7:0] x36 = u36 + 8'd1;
  wire [7:0] x37 = u37 + 8'd1;
  wire [7:0] x38 = v38 + 8'd1;
  // verilator lint_on UNOPTFLAT
  logic [7:0] q33;
  logic [7:0] z33;
  logic [7:0] y33;
  always_comb begin
    if (c33) q33 = a33;
    z33 = q33;
    q33 = b33;
    u33 = a33;
    y33 = 8'(twice(15'(x33)));
  end
  logic [7:0] q34;
  logic [7:0] z34;
  logic [7:0] y34;
  always_comb begin
    for (int i = 0; i < n33; ++i) q34 = a33 + 8'(i);
    z34 = q34;
    q34 = b33;
    u34 = a33;
    y34 = 8'(twice(15'(x34)));
  end
  logic [7:0] q35;
  logic [7:0] z35;
  logic [7:0] y35;
  always_comb begin
    begin : blk35
      if (c33) disable blk35;
      q35 = a33;
    end
    z35 = q35;
    q35 = b33;
    u35 = a33;
    y35 = 8'(twice(15'(x35)));
  end
  // verilator lint_off LATCH
  logic [7:0] q36;
  logic [7:0] z36;
  logic [7:0] y36;
  always_comb begin
    for (int i = 0; i < n33; ++i) begin
      if (i != 0) q36 = a33 + 8'(i);
      z36 = q36;
    end
    u36 = a33;
    y36 = 8'(twice(15'(x36)));
  end
  // verilator lint_on LATCH
  // verilator lint_off ALWCOMBORDER
  // verilator lint_off UNOPTFLAT
  logic [7:0] q37;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z37;
  logic [7:0] y37;
  always_comb begin
    z37 = 8'd0;
    if (c33) z37 = q37;
    else q37 = a33;
    q37 = b33;
    u37 = a33;
    y37 = 8'(twice(15'(x37)));
  end
  // verilator lint_on ALWCOMBORDER
  // Test: the read is in a branch, a write of what it reads is in the other branch and after the
  // 'if'
  logic [7:0] y38;
  logic [7:0] z38;
  always_comb begin
    y38 = 8'd0;
    if (c33) y38 = x38;
    else v38 = a33;
    v38 = b33;
    z38 = 8'(twice(15'(y38)));
  end

  // Test: as above, the variable read written in only one branch of an 'if', or partly in each
  // verilator lint_off UNOPTFLAT
  logic [7:0] u39;
  logic [7:0] u40;
  logic [7:0] u41;
  wire [7:0] x39 = u39 + 8'd1;
  wire [7:0] x40 = u40 + 8'd1;
  wire [7:0] x41 = u41 + 8'd1;
  // verilator lint_on UNOPTFLAT
  // verilator lint_off LATCH
  logic [7:0] q39;
  logic [7:0] r39;
  logic [7:0] z39;
  logic [7:0] y39;
  always_comb begin
    if (c33) r39 = b33;
    else q39 = a33;
    z39 = q39;
    q39 = b33;
    u39 = a33;
    y39 = 8'(twice(15'(x39)));
  end
  logic [7:0] q40;
  logic [7:0] r40;
  logic [7:0] z40;
  logic [7:0] y40;
  always_comb begin
    if (c33) q40 = a33;
    else r40 = b33;
    z40 = q40;
    q40 = b33;
    u40 = a33;
    y40 = 8'(twice(15'(x40)));
  end
  // verilator lint_on LATCH
  logic [7:0] q41;
  logic [7:0] z41;
  logic [7:0] y41;
  always_comb begin
    if (c33) q41[3:0] = a33[3:0];
    else q41[7:4] = a33[7:4];
    z41 = q41;
    q41 = b33;
    u41 = a33;
    y41 = 8'(twice(15'(x41)));
  end


  // Test: as above, a later write of other bits of what is read first
  // verilator lint_off UNOPTFLAT
  logic [7:0] u42;
  wire [7:0] x42 = u42 + 8'd1;
  // verilator lint_off ALWCOMBORDER
  logic [7:0] q42;
  // verilator lint_on UNOPTFLAT
  logic [7:0] z42;
  logic [7:0] y42;
  always_comb begin
    q42[7:4] = a33[7:4];
    z42 = q42;
    q42[7:4] = b33[7:4];
    u42 = a33;
    q42[3:0] = b33[3:0];
    y42 = 8'(twice(15'(x42)));
  end
  // verilator lint_on ALWCOMBORDER
  // Test: the read is in a case item, exclusive with too many writes of what its expression
  // reads to keep them all, so a temporary is used
  logic [8:0] s43;
  logic [7:0] v43[300];
  // verilator lint_off UNOPTFLAT
  wire [7:0] t43 =
      v43[0] + v43[1] + v43[2] + v43[3] + v43[4] + v43[5] + v43[6] + v43[7] +
      v43[8] + v43[9] + v43[10] + v43[11] + v43[12] + v43[13] + v43[14] + v43[15] +
      v43[16] + v43[17] + v43[18] + v43[19] + v43[20] + v43[21] + v43[22] + v43[23] +
      v43[24] + v43[25] + v43[26] + v43[27] + v43[28] + v43[29] + v43[30] + v43[31] +
      v43[32] + v43[33] + v43[34] + v43[35] + v43[36] + v43[37] + v43[38] + v43[39] +
      v43[40] + v43[41] + v43[42] + v43[43] + v43[44] + v43[45] + v43[46] + v43[47] +
      v43[48] + v43[49] + v43[50] + v43[51] + v43[52] + v43[53] + v43[54] + v43[55] +
      v43[56] + v43[57] + v43[58] + v43[59] + v43[60] + v43[61] + v43[62] + v43[63] +
      v43[64] + v43[65] + v43[66] + v43[67] + v43[68] + v43[69] + v43[70] + v43[71] +
      v43[72] + v43[73] + v43[74] + v43[75] + v43[76] + v43[77] + v43[78] + v43[79] +
      v43[80] + v43[81] + v43[82] + v43[83] + v43[84] + v43[85] + v43[86] + v43[87] +
      v43[88] + v43[89] + v43[90] + v43[91] + v43[92] + v43[93] + v43[94] + v43[95] +
      v43[96] + v43[97] + v43[98] + v43[99] + v43[100] + v43[101] + v43[102] + v43[103] +
      v43[104] + v43[105] + v43[106] + v43[107] + v43[108] + v43[109] + v43[110] + v43[111] +
      v43[112] + v43[113] + v43[114] + v43[115] + v43[116] + v43[117] + v43[118] + v43[119] +
      v43[120] + v43[121] + v43[122] + v43[123] + v43[124] + v43[125] + v43[126] + v43[127] +
      v43[128] + v43[129] + v43[130] + v43[131] + v43[132] + v43[133] + v43[134] + v43[135] +
      v43[136] + v43[137] + v43[138] + v43[139] + v43[140] + v43[141] + v43[142] + v43[143] +
      v43[144] + v43[145] + v43[146] + v43[147] + v43[148] + v43[149] + v43[150] + v43[151] +
      v43[152] + v43[153] + v43[154] + v43[155] + v43[156] + v43[157] + v43[158] + v43[159] +
      v43[160] + v43[161] + v43[162] + v43[163] + v43[164] + v43[165] + v43[166] + v43[167] +
      v43[168] + v43[169] + v43[170] + v43[171] + v43[172] + v43[173] + v43[174] + v43[175] +
      v43[176] + v43[177] + v43[178] + v43[179] + v43[180] + v43[181] + v43[182] + v43[183] +
      v43[184] + v43[185] + v43[186] + v43[187] + v43[188] + v43[189] + v43[190] + v43[191] +
      v43[192] + v43[193] + v43[194] + v43[195] + v43[196] + v43[197] + v43[198] + v43[199] +
      v43[200] + v43[201] + v43[202] + v43[203] + v43[204] + v43[205] + v43[206] + v43[207] +
      v43[208] + v43[209] + v43[210] + v43[211] + v43[212] + v43[213] + v43[214] + v43[215] +
      v43[216] + v43[217] + v43[218] + v43[219] + v43[220] + v43[221] + v43[222] + v43[223] +
      v43[224] + v43[225] + v43[226] + v43[227] + v43[228] + v43[229] + v43[230] + v43[231] +
      v43[232] + v43[233] + v43[234] + v43[235] + v43[236] + v43[237] + v43[238] + v43[239] +
      v43[240] + v43[241] + v43[242] + v43[243] + v43[244] + v43[245] + v43[246] + v43[247] +
      v43[248] + v43[249] + v43[250] + v43[251] + v43[252] + v43[253] + v43[254] + v43[255] +
      v43[256] + v43[257] + v43[258] + v43[259] + v43[260] + v43[261] + v43[262] + v43[263] +
      v43[264] + v43[265] + v43[266] + v43[267] + v43[268] + v43[269] + v43[270] + v43[271] +
      v43[272] + v43[273] + v43[274] + v43[275] + v43[276] + v43[277] + v43[278] + v43[279] +
      v43[280] + v43[281] + v43[282] + v43[283] + v43[284] + v43[285] + v43[286] + v43[287] +
      v43[288] + v43[289] + v43[290] + v43[291] + v43[292] + v43[293] + v43[294] + v43[295] +
      v43[296] + v43[297] + v43[298] + v43[299];
  // verilator lint_on UNOPTFLAT
  logic [7:0] d43[300];
  logic [7:0] y43;
  logic [7:0] z43;
  always_comb begin
    v43 = d43;
    y43 = 8'd0;
    if (s43 == 9'd0) v43[0] = b33;
    else if (s43 == 9'd1) v43[1] = b33;
    else if (s43 == 9'd2) v43[2] = b33;
    else if (s43 == 9'd3) v43[3] = b33;
    else if (s43 == 9'd4) v43[4] = b33;
    else if (s43 == 9'd5) v43[5] = b33;
    else if (s43 == 9'd6) v43[6] = b33;
    else if (s43 == 9'd7) v43[7] = b33;
    else if (s43 == 9'd8) v43[8] = b33;
    else if (s43 == 9'd9) v43[9] = b33;
    else if (s43 == 9'd10) v43[10] = b33;
    else if (s43 == 9'd11) v43[11] = b33;
    else if (s43 == 9'd12) v43[12] = b33;
    else if (s43 == 9'd13) v43[13] = b33;
    else if (s43 == 9'd14) v43[14] = b33;
    else if (s43 == 9'd15) v43[15] = b33;
    else if (s43 == 9'd16) v43[16] = b33;
    else if (s43 == 9'd17) v43[17] = b33;
    else if (s43 == 9'd18) v43[18] = b33;
    else if (s43 == 9'd19) v43[19] = b33;
    else if (s43 == 9'd20) v43[20] = b33;
    else if (s43 == 9'd21) v43[21] = b33;
    else if (s43 == 9'd22) v43[22] = b33;
    else if (s43 == 9'd23) v43[23] = b33;
    else if (s43 == 9'd24) v43[24] = b33;
    else if (s43 == 9'd25) v43[25] = b33;
    else if (s43 == 9'd26) v43[26] = b33;
    else if (s43 == 9'd27) v43[27] = b33;
    else if (s43 == 9'd28) v43[28] = b33;
    else if (s43 == 9'd29) v43[29] = b33;
    else if (s43 == 9'd30) v43[30] = b33;
    else if (s43 == 9'd31) v43[31] = b33;
    else if (s43 == 9'd32) v43[32] = b33;
    else if (s43 == 9'd33) v43[33] = b33;
    else if (s43 == 9'd34) v43[34] = b33;
    else if (s43 == 9'd35) v43[35] = b33;
    else if (s43 == 9'd36) v43[36] = b33;
    else if (s43 == 9'd37) v43[37] = b33;
    else if (s43 == 9'd38) v43[38] = b33;
    else if (s43 == 9'd39) v43[39] = b33;
    else if (s43 == 9'd40) v43[40] = b33;
    else if (s43 == 9'd41) v43[41] = b33;
    else if (s43 == 9'd42) v43[42] = b33;
    else if (s43 == 9'd43) v43[43] = b33;
    else if (s43 == 9'd44) v43[44] = b33;
    else if (s43 == 9'd45) v43[45] = b33;
    else if (s43 == 9'd46) v43[46] = b33;
    else if (s43 == 9'd47) v43[47] = b33;
    else if (s43 == 9'd48) v43[48] = b33;
    else if (s43 == 9'd49) v43[49] = b33;
    else if (s43 == 9'd50) v43[50] = b33;
    else if (s43 == 9'd51) v43[51] = b33;
    else if (s43 == 9'd52) v43[52] = b33;
    else if (s43 == 9'd53) v43[53] = b33;
    else if (s43 == 9'd54) v43[54] = b33;
    else if (s43 == 9'd55) v43[55] = b33;
    else if (s43 == 9'd56) v43[56] = b33;
    else if (s43 == 9'd57) v43[57] = b33;
    else if (s43 == 9'd58) v43[58] = b33;
    else if (s43 == 9'd59) v43[59] = b33;
    else if (s43 == 9'd60) v43[60] = b33;
    else if (s43 == 9'd61) v43[61] = b33;
    else if (s43 == 9'd62) v43[62] = b33;
    else if (s43 == 9'd63) v43[63] = b33;
    else if (s43 == 9'd64) v43[64] = b33;
    else if (s43 == 9'd65) v43[65] = b33;
    else if (s43 == 9'd66) v43[66] = b33;
    else if (s43 == 9'd67) v43[67] = b33;
    else if (s43 == 9'd68) v43[68] = b33;
    else if (s43 == 9'd69) v43[69] = b33;
    else if (s43 == 9'd70) v43[70] = b33;
    else if (s43 == 9'd71) v43[71] = b33;
    else if (s43 == 9'd72) v43[72] = b33;
    else if (s43 == 9'd73) v43[73] = b33;
    else if (s43 == 9'd74) v43[74] = b33;
    else if (s43 == 9'd75) v43[75] = b33;
    else if (s43 == 9'd76) v43[76] = b33;
    else if (s43 == 9'd77) v43[77] = b33;
    else if (s43 == 9'd78) v43[78] = b33;
    else if (s43 == 9'd79) v43[79] = b33;
    else if (s43 == 9'd80) v43[80] = b33;
    else if (s43 == 9'd81) v43[81] = b33;
    else if (s43 == 9'd82) v43[82] = b33;
    else if (s43 == 9'd83) v43[83] = b33;
    else if (s43 == 9'd84) v43[84] = b33;
    else if (s43 == 9'd85) v43[85] = b33;
    else if (s43 == 9'd86) v43[86] = b33;
    else if (s43 == 9'd87) v43[87] = b33;
    else if (s43 == 9'd88) v43[88] = b33;
    else if (s43 == 9'd89) v43[89] = b33;
    else if (s43 == 9'd90) v43[90] = b33;
    else if (s43 == 9'd91) v43[91] = b33;
    else if (s43 == 9'd92) v43[92] = b33;
    else if (s43 == 9'd93) v43[93] = b33;
    else if (s43 == 9'd94) v43[94] = b33;
    else if (s43 == 9'd95) v43[95] = b33;
    else if (s43 == 9'd96) v43[96] = b33;
    else if (s43 == 9'd97) v43[97] = b33;
    else if (s43 == 9'd98) v43[98] = b33;
    else if (s43 == 9'd99) v43[99] = b33;
    else if (s43 == 9'd100) v43[100] = b33;
    else if (s43 == 9'd101) v43[101] = b33;
    else if (s43 == 9'd102) v43[102] = b33;
    else if (s43 == 9'd103) v43[103] = b33;
    else if (s43 == 9'd104) v43[104] = b33;
    else if (s43 == 9'd105) v43[105] = b33;
    else if (s43 == 9'd106) v43[106] = b33;
    else if (s43 == 9'd107) v43[107] = b33;
    else if (s43 == 9'd108) v43[108] = b33;
    else if (s43 == 9'd109) v43[109] = b33;
    else if (s43 == 9'd110) v43[110] = b33;
    else if (s43 == 9'd111) v43[111] = b33;
    else if (s43 == 9'd112) v43[112] = b33;
    else if (s43 == 9'd113) v43[113] = b33;
    else if (s43 == 9'd114) v43[114] = b33;
    else if (s43 == 9'd115) v43[115] = b33;
    else if (s43 == 9'd116) v43[116] = b33;
    else if (s43 == 9'd117) v43[117] = b33;
    else if (s43 == 9'd118) v43[118] = b33;
    else if (s43 == 9'd119) v43[119] = b33;
    else if (s43 == 9'd120) v43[120] = b33;
    else if (s43 == 9'd121) v43[121] = b33;
    else if (s43 == 9'd122) v43[122] = b33;
    else if (s43 == 9'd123) v43[123] = b33;
    else if (s43 == 9'd124) v43[124] = b33;
    else if (s43 == 9'd125) v43[125] = b33;
    else if (s43 == 9'd126) v43[126] = b33;
    else if (s43 == 9'd127) v43[127] = b33;
    else if (s43 == 9'd128) v43[128] = b33;
    else if (s43 == 9'd129) v43[129] = b33;
    else if (s43 == 9'd130) v43[130] = b33;
    else if (s43 == 9'd131) v43[131] = b33;
    else if (s43 == 9'd132) v43[132] = b33;
    else if (s43 == 9'd133) v43[133] = b33;
    else if (s43 == 9'd134) v43[134] = b33;
    else if (s43 == 9'd135) v43[135] = b33;
    else if (s43 == 9'd136) v43[136] = b33;
    else if (s43 == 9'd137) v43[137] = b33;
    else if (s43 == 9'd138) v43[138] = b33;
    else if (s43 == 9'd139) v43[139] = b33;
    else if (s43 == 9'd140) v43[140] = b33;
    else if (s43 == 9'd141) v43[141] = b33;
    else if (s43 == 9'd142) v43[142] = b33;
    else if (s43 == 9'd143) v43[143] = b33;
    else if (s43 == 9'd144) v43[144] = b33;
    else if (s43 == 9'd145) v43[145] = b33;
    else if (s43 == 9'd146) v43[146] = b33;
    else if (s43 == 9'd147) v43[147] = b33;
    else if (s43 == 9'd148) v43[148] = b33;
    else if (s43 == 9'd149) v43[149] = b33;
    else if (s43 == 9'd150) y43 = t43;
    else if (s43 == 9'd151) v43[151] = b33;
    else if (s43 == 9'd152) v43[152] = b33;
    else if (s43 == 9'd153) v43[153] = b33;
    else if (s43 == 9'd154) v43[154] = b33;
    else if (s43 == 9'd155) v43[155] = b33;
    else if (s43 == 9'd156) v43[156] = b33;
    else if (s43 == 9'd157) v43[157] = b33;
    else if (s43 == 9'd158) v43[158] = b33;
    else if (s43 == 9'd159) v43[159] = b33;
    else if (s43 == 9'd160) v43[160] = b33;
    else if (s43 == 9'd161) v43[161] = b33;
    else if (s43 == 9'd162) v43[162] = b33;
    else if (s43 == 9'd163) v43[163] = b33;
    else if (s43 == 9'd164) v43[164] = b33;
    else if (s43 == 9'd165) v43[165] = b33;
    else if (s43 == 9'd166) v43[166] = b33;
    else if (s43 == 9'd167) v43[167] = b33;
    else if (s43 == 9'd168) v43[168] = b33;
    else if (s43 == 9'd169) v43[169] = b33;
    else if (s43 == 9'd170) v43[170] = b33;
    else if (s43 == 9'd171) v43[171] = b33;
    else if (s43 == 9'd172) v43[172] = b33;
    else if (s43 == 9'd173) v43[173] = b33;
    else if (s43 == 9'd174) v43[174] = b33;
    else if (s43 == 9'd175) v43[175] = b33;
    else if (s43 == 9'd176) v43[176] = b33;
    else if (s43 == 9'd177) v43[177] = b33;
    else if (s43 == 9'd178) v43[178] = b33;
    else if (s43 == 9'd179) v43[179] = b33;
    else if (s43 == 9'd180) v43[180] = b33;
    else if (s43 == 9'd181) v43[181] = b33;
    else if (s43 == 9'd182) v43[182] = b33;
    else if (s43 == 9'd183) v43[183] = b33;
    else if (s43 == 9'd184) v43[184] = b33;
    else if (s43 == 9'd185) v43[185] = b33;
    else if (s43 == 9'd186) v43[186] = b33;
    else if (s43 == 9'd187) v43[187] = b33;
    else if (s43 == 9'd188) v43[188] = b33;
    else if (s43 == 9'd189) v43[189] = b33;
    else if (s43 == 9'd190) v43[190] = b33;
    else if (s43 == 9'd191) v43[191] = b33;
    else if (s43 == 9'd192) v43[192] = b33;
    else if (s43 == 9'd193) v43[193] = b33;
    else if (s43 == 9'd194) v43[194] = b33;
    else if (s43 == 9'd195) v43[195] = b33;
    else if (s43 == 9'd196) v43[196] = b33;
    else if (s43 == 9'd197) v43[197] = b33;
    else if (s43 == 9'd198) v43[198] = b33;
    else if (s43 == 9'd199) v43[199] = b33;
    else if (s43 == 9'd200) v43[200] = b33;
    else if (s43 == 9'd201) v43[201] = b33;
    else if (s43 == 9'd202) v43[202] = b33;
    else if (s43 == 9'd203) v43[203] = b33;
    else if (s43 == 9'd204) v43[204] = b33;
    else if (s43 == 9'd205) v43[205] = b33;
    else if (s43 == 9'd206) v43[206] = b33;
    else if (s43 == 9'd207) v43[207] = b33;
    else if (s43 == 9'd208) v43[208] = b33;
    else if (s43 == 9'd209) v43[209] = b33;
    else if (s43 == 9'd210) v43[210] = b33;
    else if (s43 == 9'd211) v43[211] = b33;
    else if (s43 == 9'd212) v43[212] = b33;
    else if (s43 == 9'd213) v43[213] = b33;
    else if (s43 == 9'd214) v43[214] = b33;
    else if (s43 == 9'd215) v43[215] = b33;
    else if (s43 == 9'd216) v43[216] = b33;
    else if (s43 == 9'd217) v43[217] = b33;
    else if (s43 == 9'd218) v43[218] = b33;
    else if (s43 == 9'd219) v43[219] = b33;
    else if (s43 == 9'd220) v43[220] = b33;
    else if (s43 == 9'd221) v43[221] = b33;
    else if (s43 == 9'd222) v43[222] = b33;
    else if (s43 == 9'd223) v43[223] = b33;
    else if (s43 == 9'd224) v43[224] = b33;
    else if (s43 == 9'd225) v43[225] = b33;
    else if (s43 == 9'd226) v43[226] = b33;
    else if (s43 == 9'd227) v43[227] = b33;
    else if (s43 == 9'd228) v43[228] = b33;
    else if (s43 == 9'd229) v43[229] = b33;
    else if (s43 == 9'd230) v43[230] = b33;
    else if (s43 == 9'd231) v43[231] = b33;
    else if (s43 == 9'd232) v43[232] = b33;
    else if (s43 == 9'd233) v43[233] = b33;
    else if (s43 == 9'd234) v43[234] = b33;
    else if (s43 == 9'd235) v43[235] = b33;
    else if (s43 == 9'd236) v43[236] = b33;
    else if (s43 == 9'd237) v43[237] = b33;
    else if (s43 == 9'd238) v43[238] = b33;
    else if (s43 == 9'd239) v43[239] = b33;
    else if (s43 == 9'd240) v43[240] = b33;
    else if (s43 == 9'd241) v43[241] = b33;
    else if (s43 == 9'd242) v43[242] = b33;
    else if (s43 == 9'd243) v43[243] = b33;
    else if (s43 == 9'd244) v43[244] = b33;
    else if (s43 == 9'd245) v43[245] = b33;
    else if (s43 == 9'd246) v43[246] = b33;
    else if (s43 == 9'd247) v43[247] = b33;
    else if (s43 == 9'd248) v43[248] = b33;
    else if (s43 == 9'd249) v43[249] = b33;
    else if (s43 == 9'd250) v43[250] = b33;
    else if (s43 == 9'd251) v43[251] = b33;
    else if (s43 == 9'd252) v43[252] = b33;
    else if (s43 == 9'd253) v43[253] = b33;
    else if (s43 == 9'd254) v43[254] = b33;
    else if (s43 == 9'd255) v43[255] = b33;
    else if (s43 == 9'd256) v43[256] = b33;
    else if (s43 == 9'd257) v43[257] = b33;
    else if (s43 == 9'd258) v43[258] = b33;
    else if (s43 == 9'd259) v43[259] = b33;
    else if (s43 == 9'd260) v43[260] = b33;
    else if (s43 == 9'd261) v43[261] = b33;
    else if (s43 == 9'd262) v43[262] = b33;
    else if (s43 == 9'd263) v43[263] = b33;
    else if (s43 == 9'd264) v43[264] = b33;
    else if (s43 == 9'd265) v43[265] = b33;
    else if (s43 == 9'd266) v43[266] = b33;
    else if (s43 == 9'd267) v43[267] = b33;
    else if (s43 == 9'd268) v43[268] = b33;
    else if (s43 == 9'd269) v43[269] = b33;
    else if (s43 == 9'd270) v43[270] = b33;
    else if (s43 == 9'd271) v43[271] = b33;
    else if (s43 == 9'd272) v43[272] = b33;
    else if (s43 == 9'd273) v43[273] = b33;
    else if (s43 == 9'd274) v43[274] = b33;
    else if (s43 == 9'd275) v43[275] = b33;
    else if (s43 == 9'd276) v43[276] = b33;
    else if (s43 == 9'd277) v43[277] = b33;
    else if (s43 == 9'd278) v43[278] = b33;
    else if (s43 == 9'd279) v43[279] = b33;
    else if (s43 == 9'd280) v43[280] = b33;
    else if (s43 == 9'd281) v43[281] = b33;
    else if (s43 == 9'd282) v43[282] = b33;
    else if (s43 == 9'd283) v43[283] = b33;
    else if (s43 == 9'd284) v43[284] = b33;
    else if (s43 == 9'd285) v43[285] = b33;
    else if (s43 == 9'd286) v43[286] = b33;
    else if (s43 == 9'd287) v43[287] = b33;
    else if (s43 == 9'd288) v43[288] = b33;
    else if (s43 == 9'd289) v43[289] = b33;
    else if (s43 == 9'd290) v43[290] = b33;
    else if (s43 == 9'd291) v43[291] = b33;
    else if (s43 == 9'd292) v43[292] = b33;
    else if (s43 == 9'd293) v43[293] = b33;
    else if (s43 == 9'd294) v43[294] = b33;
    else if (s43 == 9'd295) v43[295] = b33;
    else if (s43 == 9'd296) v43[296] = b33;
    else if (s43 == 9'd297) v43[297] = b33;
    else if (s43 == 9'd298) v43[298] = b33;
    else if (s43 == 9'd299) v43[299] = b33;
    z43 = 8'(twice(15'(y43)));
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a33 = 8'(m * 37 + 5);
      b33 = 8'(m * 11 + 1);
      c33 = m[0];
      s43 = m[1] ? 9'd150 : 9'(m * 41);
      for (int k = 0; k < 300; ++k) d43[k] = a33 + 8'(k);
      #1;
      `checkh(z33, c33 ? a33 : b33);
      `checkh(z34, 8'(a33 + 8'd1));
      `checkh(z35, c33 ? b33 : a33);
      `checkh(z36, 8'(a33 + 8'd1));
      `checkh(z37, c33 ? b33 : 8'd0);
      `checkh(y33, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y34, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y35, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y36, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y37, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y38, c33 ? 8'(b33 + 8'd1) : 8'd0);
      `checkh(z39, c33 ? b33 : a33);
      `checkh(z40, c33 ? a33 : b33);
      `checkh(z41, c33 ? {b33[7:4], a33[3:0]} : {a33[7:4], b33[3:0]});
      `checkh(y39, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y40, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(y41, 8'(2 * 8'(a33 + 8'd1)));
      `checkh(z42, {a33[7:4], b33[3:0]});
      `checkh(y42, 8'(2 * 8'(a33 + 8'd1)));
      begin
        logic [7:0] sum43;
        sum43 = 8'd0;
        for (int k = 0; k < 300; ++k) sum43 = sum43 + 8'(a33 + 8'(k));
        `checkh(y43, s43 == 9'd150 ? sum43 : 8'd0);
        `checkh(z43, 8'(2 * (s43 == 9'd150 ? sum43 : 8'd0)));
      end
    end
  end

endmodule
