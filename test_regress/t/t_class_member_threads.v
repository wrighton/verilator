// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Without TEST_IFACE or TEST_COPY, test pushing to a queue member and calling a virtual method
`ifndef TEST_IFACE
`ifndef TEST_COPY
`define TEST_QUEUE
`endif
`endif

class Obj;
  int q[$];
  int sum;
  virtual function void add(int v);
    sum += v;
  endfunction
endclass

class Counted extends Obj;
  int calls;
  virtual function void add(int v);
    super.add(v);
    ++calls;
  endfunction
endclass

// A method of an interface class implemented in a base class of the class implementing it
interface class IPut;
  pure virtual function void put(int v);
endclass

class PutBase;
  int q[$];
  virtual function void put(int v);
    q.push_back(v);
  endfunction
endclass

class PutImpl extends PutBase implements IPut;
endclass

class Box;
  int q[$];
endclass

// Two independent clocked processes, changing or reading one object through handles of their
// own, with work of their own to run in parallel
module t;
  logic clk = 0;
  always #5 clk = ~clk;

`ifdef TEST_QUEUE
  // Pushing to a queue member, and calling a virtual method changing members
  Counted counted = new;
  Obj obj = counted;
  int sum_a = 0;
  int sum_b = 0;

  logic [31:0] a[16] = '{default: 32'd1};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = a[15];
    automatic Obj h = obj;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd1103515245 + a[i] + i;
      a[i] <= t;
    end
    h.q.push_back(1);
    h.add(int'(t[7:0]));
    sum_a <= sum_a + int'(t[7:0]);
  end

  logic [31:0] b[16] = '{default: 32'd7};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = b[15];
    automatic Obj h = obj;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd22695477 + b[i] + i;
      b[i] <= t;
    end
    h.q.push_back(2);
    h.add(int'(t[7:0]));
    sum_b <= sum_b + int'(t[7:0]);
  end

`endif

`ifdef TEST_IFACE
  // Calling an interface class method
  PutImpl put_impl = new;
  IPut put_if = put_impl;

  logic [31:0] c[16] = '{default: 32'd3};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = c[15];
    automatic IPut h = put_if;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd1664525 + c[i] + i;
      c[i] <= t;
    end
    h.put(1);
  end

  logic [31:0] d[16] = '{default: 32'd5};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = d[15];
    automatic IPut h = put_if;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd134775813 + d[i] + i;
      d[i] <= t;
    end
    h.put(2);
  end

`endif

`ifdef TEST_COPY
  // A shallow copy, reading the members another process changes
  Box box = new;
  Box last_copy;
  int pushed = 0;
  int copied = 0;

  logic [31:0] e[16] = '{default: 32'd9};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = e[15];
    automatic Box h = box;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd69069 + e[i] + i;
      e[i] <= t;
    end
    h.q.push_back(1);
    pushed <= pushed + 1;
  end

  logic [31:0] f[16] = '{default: 32'd11};
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = f[15];
    automatic Box h = box;
    automatic Box copy;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd214013 + f[i] + i;
      f[i] <= t;
    end
    copy = new h;
    last_copy = copy;
    copied <= copied + 1;
  end

  // The objects after the processes have run
  final begin
    `checkd(box.q.size(), 20000);
    `checkd(last_copy.q.size() >= 19999, 1'b1);
  end

`endif

  int cyc = 0;
  always @(negedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 19999) begin
`ifdef TEST_IFACE
      `checkd(put_impl.q.size(), 40000);
      `checkd(put_impl.q.sum(), 60000);
`elsif TEST_COPY
      `checkd(pushed, 20000);
      `checkd(copied, 20000);
`else
      `checkd(obj.q.size(), 40000);
      `checkd(obj.q.sum(), 60000);
      `checkd(obj.sum, sum_a + sum_b);
      `checkd(counted.calls, 40000);
`endif
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
