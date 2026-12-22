// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

function bit check_string(string s);
  if (s inside {"RW", "WO"}) return 1'b1;
  return 1'b0;
endfunction

function bit check_double(real d);
  if (d inside {0.0, 2.5}) return 1'b1;
  return 1'b0;
endfunction

class Cls;
endclass

function bit check_handle(Cls c, Cls a, Cls b);
  if (c inside {a, b}) return 1'b1;
  return 1'b0;
endfunction

function bit check_string_range(string s);
  return s inside {["a rock":"hard place"]};
endfunction

function bit check_double_range(real d);
  case (d) inside
    [1.0:2.0], [3.0:4.0]: return 1'b1;
    default: return 1'b0;
  endcase
endfunction

function bit check_signed_range(int i);
  case (i) inside
    [-5:5]: return i inside {[-5:5]};
    default: return 1'b0;
  endcase
endfunction

function int check_case_ranges(string s, real d);
  case (s) inside
    ["a":"c"]: return 1;
    default: ;
  endcase
  case (d) inside
    [1:2]: return 2;
    default: return 0;
  endcase
endfunction

function bit check_case_upper_real(int n);
  case (n) inside
    [1:2.5]: return 1'b1;
    default: return 1'b0;
  endcase
endfunction

function bit check_case_upper_wide(logic [7:0] x);
  case (x) inside
    [8'd0:16'd300]: return 1'b1;
    default: return 1'b0;
  endcase
endfunction

function bit check_upper_wide(logic [7:0] x);
  return x inside {[8'd0:16'd300]};
endfunction

module t;
  typedef real real_t;
  typedef string string_t;

  initial begin
    begin
      // Ranges of nonintegral values, at runtime
      `checkd(check_string_range("a rock"), 1'b1);
      `checkd(check_string_range("b"), 1'b1);
      `checkd(check_string_range("hard place"), 1'b1);
      `checkd(check_string_range("a"), 1'b0);
      `checkd(check_string_range("i"), 1'b0);
      `checkd(check_double_range(1.0), 1'b1);
      `checkd(check_double_range(1.5), 1'b1);
      `checkd(check_double_range(2.0), 1'b1);
      `checkd(check_double_range(3.5), 1'b1);
      `checkd(check_double_range(2.5), 1'b0);
    end
    begin
      // Ranges of nonintegral values, known at compile time
      real r;
      string s;
      real_t tr;
      string_t ts;
      r = 1.5;
      s = "bb";
      tr = 2.25;
      ts = "bb";
      `checkd(r inside {[1.0:2.0]}, 1'b1);
      `checkd(r inside {[2:3]}, 1'b0);
      `checkd(s inside {["a":"c"]}, 1'b1);
      `checkd(s inside {["c":"d"]}, 1'b0);
      `checkd(tr inside {[1.1:2.1]}, 1'b0);
      `checkd(tr inside {[2.2:2.3]}, 1'b1);
      `checkd(ts inside {["a":"c"]}, 1'b1);
      `checkd(ts inside {["c":"d"]}, 1'b0);
    end
    begin
      // Range bounds converted to the case expression type
      `checkd(check_case_ranges("b", 0.0), 1);
      `checkd(check_case_ranges("d", 1.5), 2);
      `checkd(check_case_ranges("d", 2.5), 0);
    end
    begin
      // Both bounds determine the comparison type
      int n;
      logic [7:0] x;
      n = 3;
      x = 100;
      `checkd(check_case_upper_real(3), 1'b0);
      `checkd(check_case_upper_real(2), 1'b1);
      `checkd(check_case_upper_wide(100), 1'b1);
      `checkd(n inside {[1:2.5]}, 1'b0);
      `checkd(n inside {[2.5:3]}, 1'b1);
      `checkd(check_upper_wide(x), 1'b1);
    end
    begin
      // Class handles compare by equality
      Cls c1;
      Cls c2;
      Cls cnull;
      bit in_handle;
      c1 = new;
      c2 = new;
      `checkd(check_handle(c1, c2, c1), 1'b1);
      `checkd(check_handle(c1, c2, cnull), 1'b0);
      `checkd(check_handle(cnull, c2, cnull), 1'b1);
      in_handle = c1 inside {c2, null};
      `checkd(in_handle, 1'b0);
      in_handle = c2 inside {c1, c2};
      `checkd(in_handle, 1'b1);
    end
    begin
      // Ranges with negative bounds compare signed
      int count;
      count = 0;
      for (int i = -7; i <= 7; ++i) count += check_signed_range(i);
      `checkd(count, 11);
      `checkd(check_signed_range(-3), 1'b1);
      `checkd(check_signed_range(-6), 1'b0);
    end

    if (!check_string("WO")) $stop;
    if (!check_string("RW")) $stop;
    if (check_string("ABC")) $stop;
    if (!check_double(0.0)) $stop;
    if (!check_double(2.5)) $stop;
    if (check_double(1.0)) $stop;

    $display("*-* All Finished *-*");
    $finish;
  end

  // Class handles are compared by equality, also as a value assigned (IEEE 1800-2023 8.4)
  class Handle;
  endclass
  class SubHandle extends Handle;
  endclass
  initial begin
    automatic Handle a = new;
    automatic Handle b = a;
    automatic Handle c = new;
    automatic Handle n = null;
    automatic SubHandle d = new;
    automatic Handle ad = d;
    automatic bit r;
    automatic int k = 0;
    r = a inside {b};
    if (r !== 1'b1) $stop;
    r = a inside {c, b};
    if (r !== 1'b1) $stop;
    r = a inside {c};
    if (r !== 1'b0) $stop;
    r = n inside {null};
    if (r !== 1'b1) $stop;
    r = ad inside {d};
    if (r !== 1'b1) $stop;
    case (a) inside
      c: k = 1;
      b: k = 2;
      default: k = 3;
    endcase
    if (k != 2) $stop;
  end
endmodule
