// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Cls;
  rand real r;
  rand int i;
  // A dist of a real, or of an integral value, with a range of the other: the range reports it
  constraint c_r {r dist {[2 +/- 1] :/ 1};}
  constraint c_i {i dist {[2.0 +/- 1.0] :/ 1};}
endclass

module t;
  int n;
  function int f();
    ++n;
    return n;
  endfunction

  typedef real rt;
  rt rr = 2.4;
  bit [7:0] a8 = 8'd254;
  int i = 254;
  real r = 2.5;
  int z = 0;
  real rz = 0.0;
  bit b;

  initial begin
    b = 3 inside {[f() +/- 2]};
    `checkh(b, 1'b0);
    b = 3 inside {[$urandom +/- 1]};
    `checkh(b, 1'b0);
    // verilator lint_off REALCVT
    b = rr inside {[64'sd2 +/- 64'sd0]};
    `checkh(b, 1'b0);
    // verilator lint_on REALCVT
    b = a8 inside {[2 +/- 4]};
    `checkh(b, 1'b0);
    b = i inside {[a8 +/- 3]};
    `checkh(b, 1'b0);
    b = a8 inside {[a8 +/- 3], 1000};
    `checkh(b, 1'b0);
    b = r inside {[2 +/- 1]};
    `checkh(b, 1'b0);
    b = i inside {[2.0 +/- 1]};
    `checkh(b, 1'b0);
    b = z inside {3, [f() +/- 1]};
    `checkh(b, 1'b0);
    case (i) inside
      [10.0 +/- 2.0]: `stop;
      default: ;
    endcase
    case (r) inside
      [r +/- 2.0]: `stop;
      default: ;
    endcase
    case (rz) inside
      7.5, [0.0 +/- 0.5]: `stop;
    endcase
    begin
      automatic Cls c = new;
      `checkh(c.i, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
