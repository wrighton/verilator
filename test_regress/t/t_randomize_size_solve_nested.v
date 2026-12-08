// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,lo,hi) do if ((gotv) < (lo) || (gotv) > (hi)) begin $write("%%Error: %s:%0d:  got=%0d exp=[%0d:%0d]\n", `__FILE__,`__LINE__, (gotv), (lo), (hi)); `stop; end while(0);
// verilog_format: on

// Arrays of arrays whose outer size is fixed while the sizes of their elements are free, or
// follow a random variable. The values printed for a given seed are the golden ones.

class DynDyn;
  rand bit [6:0] nn[][];
  constraint c_size {
    nn.size() == 2;
    foreach (nn[i]) nn[i].size() inside {[1:3]};
  }
endclass

class QueueQueue;
  rand bit [14:0] qq[$][$];
  rand bit [2:0] k;
  constraint c_size {
    qq.size() == 2;
    k inside {[1:4]};
    foreach (qq[i]) qq[i].size() == int'(k);
  }
endclass

class DynQueue;
  rand bit [32:0] dq[][$];
  constraint c_size {
    dq.size() == 3;
    foreach (dq[i]) dq[i].size() inside {[0:2]};
  }
endclass

class QueueDyn;
  rand bit [4:0] qd[$][];
  rand int unsigned k;
  constraint c_size {
    qd.size() == 2;
    k inside {[1:3]};
    foreach (qd[i]) qd[i].size() == k;
  }
endclass

class FixedOuter;
  rand bit [6:0] f[3][];
  rand bit [6:0] s[];
  constraint c_size {
    s.size() == 2;
    foreach (f[i]) f[i].size() inside {[1:3]};
  }
endclass

class Inner;
  rand bit [6:0] nn[$][];
endclass

class MemberNested;
  rand Inner o;
  rand bit [4:0] s[];
  constraint c_size {
    o.nn.size() == 2;
    foreach (o.nn[i]) o.nn[i].size() inside {[1:2]};
    s.size() == 2;
  }
  function new;
    o = new;
  endfunction
endclass

module t;
  initial begin
    begin
      automatic DynDyn obj = new;
      automatic int randomize_result;
      obj.srandom(11);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.nn.size(), 2);
        foreach (obj.nn[i]) `checkr(obj.nn[i].size(), 1, 3);
        $display("DynDyn %p", obj.nn);
      end
    end
    begin
      automatic QueueQueue obj = new;
      automatic int randomize_result;
      obj.srandom(17);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.qq.size(), 2);
        `checkr(obj.k, 1, 4);
        foreach (obj.qq[i]) `checkd(obj.qq[i].size(), int'(obj.k));
        $display("QueueQueue k=%0d %p", obj.k, obj.qq);
      end
    end
    begin
      automatic DynQueue obj = new;
      automatic int randomize_result;
      obj.srandom(23);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.dq.size(), 3);
        foreach (obj.dq[i]) `checkr(obj.dq[i].size(), 0, 2);
        $display("DynQueue %p", obj.dq);
      end
    end
    begin
      automatic QueueDyn obj = new;
      automatic int randomize_result;
      obj.srandom(29);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.qd.size(), 2);
        `checkr(obj.k, 1, 3);
        foreach (obj.qd[i]) `checkd(obj.qd[i].size(), obj.k);
        $display("QueueDyn k=%0d %p", obj.k, obj.qd);
      end
    end
    begin
      automatic FixedOuter obj = new;
      automatic int randomize_result;
      obj.srandom(35);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.s.size(), 2);
        foreach (obj.f[i]) `checkr(obj.f[i].size(), 1, 3);
        $display("FixedOuter %p %p", obj.f, obj.s);
      end
    end
    begin
      automatic MemberNested obj = new;
      automatic int randomize_result;
      obj.srandom(41);
      for (int n = 0; n < 8; ++n) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.o.nn.size(), 2);
        foreach (obj.o.nn[i]) `checkr(obj.o.nn[i].size(), 1, 2);
        `checkd(obj.s.size(), 2);
        $display("MemberNested %p %p", obj.o.nn, obj.s);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
