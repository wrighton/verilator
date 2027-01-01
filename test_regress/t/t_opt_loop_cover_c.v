// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0)

// An assignment a loop overwrites stays where C++ code or another process may see it before
module t;
  logic [31:0] x = 5;
  logic [31:0] seen = 0;
  logic [31:0] later = 0;
  int k;

  import "DPI-C" context function void set_scope();
  export "DPI-C" function see;
  export "DPI-C" function get;
  function void see();
    seen = x;
  endfunction
  function int get();
    return x;
  endfunction

  initial begin
    set_scope();
    // C++ reads the variable
    x = '1;
    for (int i = 0; i < 32; ++i) begin
      if (i == 0) $c("extern void cpp_see(); cpp_see();");
      x[i] = 1'b0;
    end
    `checkh(x, 0);
    `checkh(seen, '1);
    x = 5;
    x = '1;
    for (int i = 0; i < 32; ++i) x[i] = 1'($c32("[] { extern int cpp_get(); return cpp_get(); }()") >> 31);
    `checkh(x, '1);
    x = 5;
    x = '1;
    seen = $c32("[] { extern int cpp_get(); return cpp_get(); }()");
    for (int i = 0; i < 32; ++i) x[i] = 1'b0;
    `checkh(seen, '1);
    // Another process reads the variable while the loop waits
    x = 5;
    fork
      #2 later = x;
      #3;
    join_none
    x = '1;
    for (int i = 0; i < 32; ++i) begin
      x[i] = 1'b0;
      if (i == 3) wait fork;
    end
    `checkh(x, 0);
    `checkh(later, 32'hfffffff0);
    // Another process writes the loop variable
    fork
      #1 k = 30;
    join_none
    x = '1;
    for (k = 0; k < 32; ++k) begin
      x[k] = 1'b0;
      if (k == 3) wait fork;
    end
    `checkh(x, 32'h7ffffff0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
