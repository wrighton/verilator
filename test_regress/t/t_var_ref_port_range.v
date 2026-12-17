// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A ref port may be connected to a variable of an equivalent type with other
// bounds (IEEE 1800-2023 6.22.2, 23.3.3.2). The port is then another name for
// that variable, so a write at either end is seen at the other at once.
module sub_desc (
    ref logic [6:0] r
);
  function logic [6:0] get();
    return r;
  endfunction
  task set(logic [6:0] val);
    r = val;
  endtask
endmodule

module sub_signed (
    ref bit signed [14:0] r
);
  function bit signed [14:0] get();
    return r;
  endfunction
  task set(bit signed [14:0] val);
    r = val;
  endtask
endmodule

module sub_wide (
    ref logic [68:0] r
);
  function logic [68:0] get();
    return r;
  endfunction
  task set(logic [68:0] val);
    r = val;
  endtask
endmodule

typedef logic [2:0][4:0] packed2d_t;

module sub_packed2d (
    ref packed2d_t r
);
  function packed2d_t get();
    return r;
  endfunction
  task set(packed2d_t val);
    r = val;
  endtask
endmodule

module sub_queue (
    ref int q[$:1]
);
  int z[$:1];
  int y[$:1];
  initial begin
    q.push_back(42);
    // The port mixes with a variable of its own type in an expression
    y = $test$plusargs("none") ? z : q;
    `checkh(y[0], 42)
  end
endmodule

module t;
  logic [7:1] v1;
  sub_desc d1 (.r(v1));
  logic [8:2] v2;
  sub_desc d2 (.r(v2));
  initial begin
    v1 = 7'h15;
    `checkh(d1.get(), 7'h15)
    d1.set(7'h6a);
    `checkh(v1, 7'h6a)
    v2 = 7'h33;
    `checkh(d2.get(), 7'h33)
    d2.set(7'h4c);
    `checkh(v2, 7'h4c)
    `checkh(v1, 7'h6a)
  end

  bit signed [15:1] vs;
  sub_signed s (.r(vs));
  initial begin
    vs = -15'sd1234;
    `checkh(s.get(), -15'sd1234)
    s.set(-15'sd77);
    `checkh(vs, -15'sd77)
  end

  logic [70:2] vw;
  sub_wide w (.r(vw));
  initial begin
    vw = {5'h15, 64'h0123_4567_89ab_cdef};
    `checkh(w.get(), {5'h15, 64'h0123_4567_89ab_cdef})
    w.set({5'h0a, 64'hfedc_ba98_7654_3210});
    `checkh(vw, {5'h0a, 64'hfedc_ba98_7654_3210})
  end

  logic [3:1][5:1] vp;
  sub_packed2d p (.r(vp));
  initial begin
    vp = 15'h2b3c;
    `checkh(p.get(), 15'h2b3c)
    p.set(15'h1d4e);
    `checkh(vp, 15'h1d4e)
  end

  // A bounded queue is equivalent to an unbounded queue (IEEE 1800-2023 6.22.2)
  int vq[$];
  sub_queue sq (.q(vq));

  initial begin
    #1;
    `checkh(vq.size(), 1)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
