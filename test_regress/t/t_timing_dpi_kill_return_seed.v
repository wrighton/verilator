// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process whose import kills a child of another process, which resumes that joining process,
// keeps drawing from its own RNG when the import returns (IEEE 1800-2023 18.14.1)

module t;
  process joined;
  bit joinReturned;
  import "DPI-C" context function void c_cut_child();
  export "DPI-C" function cut_child;
  function void cut_child();
    joined.kill();
  endfunction

  initial begin
    fork
      begin
        joined = process::self();
        #10;
      end
    join
    joinReturned = 1;
  end

  initial begin
    process p;
    int unsigned want;
    int unsigned got;
    string expState;
    #1;
    p = process::self();
    p.srandom(42);
    want = $urandom;
    expState = p.get_randstate();
    p.srandom(42);
    c_cut_child();
    got = $urandom;
    `checkh(joined.status(), process::KILLED);
    `checkh(got, want);
    `checks(p.get_randstate(), expState);
    #1;
    `checkh(joinReturned, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
