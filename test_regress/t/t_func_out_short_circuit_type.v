// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Output arguments of another type than the variables they are connected to are written only if
// the short-circuit operators evaluate the call, but then always (IEEE 1800-2023 11.3.5)

module t (
    input clk
);

  function automatic bit f_out(input int s, output int v);
    v = 0;
    if (s < 0) return 1'b0;
    v = s;
    return 1'b1;
  endfunction
  function automatic bit f_narrow(input int s, output bit [6:0] v);
    v = 0;
    if (s < 0) return 1'b0;
    v = 7'(s);
    return 1'b1;
  endfunction
  function automatic bit f_wide(input int s, output bit [32:0] v);
    v = 0;
    if (s < 0) return 1'b0;
    v = 33'(s);
    return 1'b1;
  endfunction
  function automatic bit f_real(input int s, output real v);
    v = 0;
    if (s < 0) return 1'b0;
    v = real'(s);
    return 1'b1;
  endfunction

  int cyc = 0;
  bit x;  // Varies 0, 1
  int s;  // Varies -1, 0, 1, ...
  int a, b;
  int arr[3];
  bit r;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    x = cyc[0];
    s = cyc / 2 - 1;
    // verilator lint_off REALCVT
    // verilator lint_off WIDTHEXPAND
    // verilator lint_off WIDTHTRUNC
    a = 11;
    if (x && f_narrow(s, a)) a = a + 1000;
    `checkd(a, !x ? 11 : s < 0 ? 0 : s + 1000);
    a = 11;
    if (!x || f_wide(s, a)) a = a + 1000;
    `checkd(a, !x ? 1011 : s < 0 ? 0 : s + 1000);
    a = 11;
    if (x -> f_real(s, a)) a = a + 1000;
    `checkd(a, !x ? 1011 : s < 0 ? 0 : s + 1000);
    begin
      real d;
      d = 11;
      r = x && f_out(s, d);
      `checkd(int'(d), !x ? 11 : s < 0 ? 0 : s);
    end
    a = 11;
    b = 22;
    r = x ? f_narrow(s, a) : f_wide(s + 1, b);
    `checkd(a, !x ? 11 : s < 0 ? 0 : s);
    `checkd(b, x ? 22 : s + 1 < 0 ? 0 : s + 1);
    a = 11;
    r = f_narrow(s, a) || 1'b1;
    `checkd(a, s < 0 ? 0 : s);
    a = 11;
    r = f_real(s, a) & 1'b0;
    `checkd(a, s < 0 ? 0 : s);
    // Narrower argument to an element; at an index out of range nothing is written
    arr = '{default: 11};
    r = x && f_narrow(s, arr[cyc%4]);
    foreach (arr[i]) `checkd(arr[i], !x || i != cyc % 4 ? 11 : s < 0 ? 0 : s);
    // verilator lint_on REALCVT
    // verilator lint_on WIDTHEXPAND
    // verilator lint_on WIDTHTRUNC
    if (cyc == 11) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
