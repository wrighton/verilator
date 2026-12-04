// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A user module std, without the built-in std package: its class process is a user class,
// whose members --protect-ids protects, so its member's name is not printed
module \std ;
  class \process ;
    int m_process = 37;
  endclass

  initial begin
    \process p;
    p = new;
    if (p.m_process != 37) $stop;
    $display("%p", p);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module t;
  \std u_std ();
endmodule
