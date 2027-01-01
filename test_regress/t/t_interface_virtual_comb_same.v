// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Combinational logic that reads and writes members of an interface through the same virtual
// interface runs on changes of the members it reads (IEEE 1800-2023 9.2.2.2.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The virtual interfaces and members of the interfaces are also assigned in other processes
// verilator lint_off MULTIDRIVEN
// Nothing is assigned through a virtual interface not set yet
// verilator lint_off LATCH
// Some are assigned with both '=' and '<='
// verilator lint_off BLKANDNBLK

interface Iface;
  int a = 0;
  int b = 0;
  int c = 0;
  int elems[3] = '{0, 0, 0};
  logic [15:0] bits = 0;
  function automatic int get();
    return a;
  endfunction
  function automatic int getB();
    return b;
  endfunction
  function automatic int count();
    c = c + 1;
    return a;
  endfunction
endinterface

interface Outer;
  virtual Iface inner;
endinterface

class Holder;
  virtual Iface vif;
  function new(virtual Iface vif);
    this.vif = vif;
  endfunction
endclass

module t;
  localparam int N = 27;
  Iface i[N] ();
  virtual Iface v[N];
  for (genvar g = 0; g < N; ++g) initial v[g] = i[g];

  // A read and a write
  virtual Iface v0 = i[0];
  always_comb v0.b = v0.a + 1;
  // In an always @*
  virtual Iface v1 = i[1];
  always @* v1.b = v1.a + 1;
  // The member written is also read, after it is written
  virtual Iface v2 = i[2];
  always_comb begin
    v2.b = 1;
    v2.b = v2.b + v2.a;
  end
  // The logic written before what is read
  virtual Iface v3 = i[3];
  always_comb begin
    v3.b = v3.a;
    v3.c = v3.b + 1;
  end
  // The member written is overridden
  virtual Iface v15 = i[15];
  always_comb begin
    v15.b = 1;
    if (v15.a > 2) v15.b = v15.a;
  end
  // In a loop
  virtual Iface v4 = i[4];
  always_comb begin
    v4.b = 1;
    for (int n = 0; n < 3; ++n) v4.b += v4.elems[n];
  end
  // An element of a member
  virtual Iface v5 = i[5];
  always_comb v5.b = v5.elems[2] + 1;
  // Bits of the member written
  virtual Iface v6 = i[6];
  always_comb v6.bits[7:0] = v6.bits[15:8] + 8'd1;
  // Accumulating, so once for each change
  virtual Iface v7 = i[7];
  always_comb v7.b = v7.b + v7.a;
  // Through a method, that also writes a member
  virtual Iface v8 = i[8];
  always_comb v8.b = v8.get() + 1;
  virtual Iface v9 = i[9];
  always_comb v9.b = v9.count() + 1;
  // Through a function given the virtual interface
  // Which members the function reads is not known when looking for cycles
  // verilator lint_off UNOPTFLAT
  virtual Iface v10 = i[10];
  // verilator lint_on UNOPTFLAT
  function automatic int readArg(virtual Iface vif);  /*verilator no_inline_task*/
    return vif.a;
  endfunction
  always_comb v10.b = readArg(v10) + 1;
  // As an argument of a function that also writes another variable
  virtual Iface v16 = i[16];
  int out16;
  function automatic int add(int value, output int out);  /*verilator no_inline_task*/
    out = value + 7;
    return value + 1;
  endfunction
  always_comb begin
    v16.b = add(v16.a, out16);
    v16.c = out16 + 1;
  end
  // Through another process
  virtual Iface v11 = i[11];
  int copy;
  always_comb copy = v11.a;
  always_comb v11.b = copy + 1;
  // Through an element of an array, set later
  virtual Iface list[2];
  initial list[1] = i[12];
  always_comb if (list[1] != null) list[1].b = list[1].a + 1;
  // Through an object
  Holder holder = new(i[13]);
  always_comb if (holder != null) holder.vif.b = holder.vif.a + 1;
  // Through a virtual interface in another interface
  Outer outer ();
  virtual Outer vouter = outer;
  initial outer.inner = i[14];
  always_comb if (vouter.inner != null) vouter.inner.b = vouter.inner.a + 1;
  // In an unpacked structure, read by another process
  struct {
    virtual Iface vif;
    int other;
  } held;
  initial held.vif = i[20];
  // verilator lint_off ALWCOMBORDER
  always_comb held.vif.c = held.vif.b + 6;
  // verilator lint_on ALWCOMBORDER
  always_comb held.vif.b = held.vif.a + 1;
  // Members read through a function argument, and directly through an element of an array
  virtual Iface arr[2];
  initial arr = '{i[21], i[22]};
  // verilator lint_off UNOPTFLAT
  virtual Iface v21 = i[21];
  // verilator lint_on UNOPTFLAT
  function automatic int readA(virtual Iface vif);
    return vif.a;
  endfunction
  always_comb v21.c = 2 * readA(v21) + arr[1].a;
  always_comb begin
    arr[0].bits = 16'd6;
    if (arr[0].b > 5) arr[0].bits = arr[0].b[15:0];
  end
  // Of an object given to a function
  // verilator lint_off UNOPTFLAT
  Holder given = new(i[23]);
  // verilator lint_on UNOPTFLAT
  always_comb given.vif.b = readA(given.vif) + 1;
  // An always @* does not run on what only a function reads (IEEE 1800-2023 9.4.2.2)
  // verilator lint_off UNOPTFLAT
  virtual Iface star = i[18];
  // verilator lint_on UNOPTFLAT
  function automatic int readB(virtual Iface vif);
    return vif.b;
  endfunction
  always @* star.c = readB(star) + 1;
  // verilator lint_off UNOPTFLAT
  virtual Iface star_method = i[24];
  // verilator lint_on UNOPTFLAT
  always @* star_method.c = star_method.getB() + 1;
  // One element reads the member that another one writes
  virtual Iface two[2];
  initial two = '{i[25], i[26]};
  always_comb two[0].c = two[1].c + 1;
  // The virtual interface that a member is assigned through is set to another instance
  virtual Iface moved = i[19];
  always_comb moved.b = 9;
  virtual Iface moved_too = i[19];
  always_comb moved_too.c = copy + 1;
  Holder mover = new(i[19]);
  always_comb mover.vif.bits = 16'(copy + 2);
  // The virtual interface is set only after the member changed
  virtual Iface late;
  always_comb if (late != null) late.b = late.a + 1;

  int sum7 = 0;

  initial begin
    #1;
    for (int n = 1; n < 5; ++n) begin
      // Through the virtual interface, directly, and by a nonblocking assignment
      for (int k = 0; k < N; ++k) begin
        if (n == 1) v[k].a = n;
        else if (n == 3) v[k].a <= n;
      end
      if (n == 2 || n == 4) begin
        i[0].a = n;
        i[1].a = n;
        i[2].a = n;
        i[3].a = n;
        i[7].a = n;
        i[8].a = n;
        i[9].a = n;
        i[10].a = n;
        i[11].a = n;
        i[12].a = n;
        i[13].a = n;
        i[14].a = n;
        i[15].a = n;
        i[16].a = n;
        i[17].a = n;
      end
      v4.elems[0] = n;
      i[4].elems[2] = 2 * n;
      v5.elems[2] = n;
      v6.bits[15:8] = 8'(n);
      sum7 += n;
      if (n == 2) late = i[17];
      i[18].b = 10 * n;
      i[24].b = 10 * n;
      i[26].c = 10 * n;
      i[20].a = n;
      i[21].a = n;
      if (n != 2) i[22].a = n;
      i[21].b = 4 + n;
      i[23].a = n;
      if (n == 2) moved = i[6];
      #1;
      `checkd(i[0].b, n + 1);
      `checkd(i[1].b, n + 1);
      `checkd(i[2].b, n + 1);
      `checkd(i[3].b, n);
      `checkd(i[3].c, n + 1);
      `checkd(i[4].b, 3 * n + 1);
      `checkd(i[5].b, n + 1);
      `checkd(int'(i[6].bits[7:0]), n + 1);
      `checkd(i[7].b, sum7);
      `checkd(i[8].b, n + 1);
      `checkd(i[9].b, n + 1);
      `checkd(i[10].b, n + 1);
      `checkd(i[11].b, n + 1);
      `checkd(i[12].b, n + 1);
      `checkd(i[13].b, n + 1);
      `checkd(i[14].b, n + 1);
      `checkd(i[15].b, n > 2 ? n : 1);
      `checkd(i[16].b, n + 1);
      `checkd(i[16].c, n + 8);
      if (n > 1) `checkd(i[17].b, n + 1);
      `checkd(i[18].c, 1);
      `checkd(i[24].c, 1);
      `checkd(i[25].c, 10 * n + 1);
      `checkd(i[20].b, n + 1);
      `checkd(i[20].c, n + 7);
      `checkd(i[21].c, 2 * n + (n == 2 ? 1 : n));
      `checkd(int'(i[21].bits), n == 1 ? 6 : 4 + n);
      `checkd(i[23].b, n + 1);
      `checkd(i[6].b, n < 2 ? 0 : 9);
    end
    // Nothing else changes with these
    moved_too = i[0];
    mover.vif = i[0];
    #1;
    `checkd(i[0].c, 5);
    `checkd(int'(i[0].bits), 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
