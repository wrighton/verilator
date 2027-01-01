// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Typedefs of specialized classes and virtual interfaces in generate conditions, where the
// condition is the first use of the typedef, or where another module used it before

interface ifc #(
    int W = 8
);
  logic [W-1:0] data;
endinterface

class Cls #(
    type T = int
);
  T value;
  function int width();
    return $bits(value);
  endfunction
endclass

typedef Cls#(bit [2:0]) if_t;
typedef Cls#(bit [3:0]) case_t;
typedef Cls#(bit [4:0]) for_t;
typedef Cls#(bit [5:0]) after_t;
typedef Cls#(bit [8:0]) name_t;
typedef Cls#(bit [9:0]) bits_t;
typedef Cls#(bit [10:0]) both_t;
typedef Cls#(bit [11:0]) used_t;
typedef virtual ifc #(7) vif_t;

package Pkg;
  typedef Cls#(bit [7:0]) base_t;
  typedef base_t alias_t;
endpackage

// Uses the typedef outside of a generate construct
module user (
    output int width
);
  used_t c;
  initial begin
    c = new;
    width = c.width();
  end
endmodule

// Two modules with the same conditions
module first (
    output int width
);
  if (type(both_t) == type(Cls#(bit [10:0]))) begin : gen
    both_t c;
    initial begin
      c = new;
      width = c.width();
    end
  end
endmodule

module second #(
    int N = 0
) (
    output int width,
    output int width_used,
    output int width_param,
    output int width_func
);
  function automatic used_t get();
    return null;
  endfunction
  if (type(both_t) == type(Cls#(bit [10:0]))) begin : gen
    both_t c;
    initial begin
      c = new;
      width = c.width();
    end
  end
  if (type(Cls#(bit [11:0])) == type(used_t)) begin : gen_used
    used_t c;
    initial begin
      c = new;
      width_used = c.width();
    end
  end
  if (type(used_t) == type(Cls#(bit [N-1:0]))) begin : gen_param
    initial width_param = N;
  end
  if (type(get()) == type(Cls#(bit [11:0]))) begin : gen_func
    initial width_func = 12;
  end
endmodule

// Not legal with a size of zero, which is not an error where only a condition names it
class Sized #(
    int N = 1
);
  bit values[N];
  function int size();
    return $size(values);
  endfunction
endclass

module sized #(
    int N = 0
) (
    output int count
);
  initial count = 0;
  if (N > 0 && type(Sized#(N)) == type(Sized#(2))) begin : gen_and
    initial #1 ++count;
  end
  if (type(Sized#(N)) == type(Sized#(2))) begin : gen_if
    initial #1 ++count;
  end
  if ($typename(Sized#(N)) == $typename(Sized#(2))) begin : gen_name
    initial #1 ++count;
  end
  for (genvar i = 0; i < 2 && type(Sized#(N)) == type(Sized#(2)); ++i) begin : gen_for
    initial #1 ++count;
  end
  case (1)
    (N == 0): begin : gen_case_zero
    end
    (type(Sized#(N)) == type(Sized#(2))): begin : gen_case
      initial #1 ++count;
    end
    default: $error("Not selected");
  endcase
  case (type(Sized#(2)))
    type(Sized#(2)): begin : gen_type
      initial #1 ++count;
    end
    type(Sized#(N)): $error("Not selected");
    default: $error("Not selected");
  endcase
endmodule

// Uses the class after only conditions named it
module later (
    output int size
);
  if (type(Sized#(3)) == type(Sized#(2))) begin : gen
    $error("Not selected");
  end
  Sized #(3) c;
  initial begin
    c = new;
    size = c.size();
  end
endmodule

module t;
  ifc #(7) i ();
  int checked = 0;

  int width, width_first;
  int width_2[2], width_used_2[2], width_param_2[2], width_func_2[2];
  user u_user (.width);
  first u_first (.width(width_first));
  second #(11) u_second11 (width_2[0], width_used_2[0], width_param_2[0], width_func_2[0]);
  second #(12) u_second12 (width_2[1], width_used_2[1], width_param_2[1], width_func_2[1]);
  int count_0, count_2, size;
  sized #(0) u_sized0 (count_0);
  sized #(2) u_sized2 (count_2);
  later u_later (.size);

  if (type(if_t) == type(Cls#(bit [2:0]))) begin : gen_if
    if_t c;
    initial begin
      c = new;
      `checkd(c.width(), 3);
      ++checked;
    end
  end

  if (type(if_t) == type(Cls#(bit [3:0]))) begin : gen_other
    $error("Not selected");
  end

  case (type(case_t))
    type(if_t): $error("Not selected");
    type(Cls#(bit [3:0])): begin : gen_case
      case_t c;
      initial begin
        c = new;
        `checkd(c.width(), 4);
        ++checked;
      end
    end
    default: $error("Not selected");
  endcase

  for (genvar n = 0; n < 2 && type(for_t) == type(Cls#(bit [4:0])); ++n) begin : gen_for
    for_t c;
    initial begin
      c = new;
      `checkd(c.width(), 5);
      ++checked;
    end
  end

  if ($bits(bits_t) + 1 != 0) begin : gen_bits
    bits_t c;
    initial begin
      c = new;
      `checkd(c.width(), 10);
      ++checked;
    end
  end

  if ($typename(name_t) == $typename(Cls#(bit [8:0]))) begin : gen_name
    name_t c;
    initial begin
      c = new;
      `checkd(c.width(), 9);
      ++checked;
    end
  end

  // Used only after the generate construct
  if (type(after_t) == type(int)) begin : gen_after
    $error("Not selected");
  end
  after_t c_after;

  if (type(vif_t) == type(virtual ifc #(8))) begin : gen_vif_other
    $error("Not selected");
  end
  if (type(vif_t) == type(virtual ifc #(7))) begin : gen_vif
    vif_t v;
    initial begin
      v = i;
      v.data = 7'h55;
      #1;
      `checkd(i.data, 7'h55);
      `checkd($bits(v.data), 7);
      ++checked;
    end
  end

  if (type(Pkg::alias_t) != type(int)) begin : gen_alias
    Pkg::alias_t c;
    initial begin
      c = new;
      `checkd(c.width(), 8);
      ++checked;
    end
  end

  initial begin
    c_after = new;
    `checkd(c_after.width(), 6);
    #2;
    `checkd(checked, 8);
    `checkd(width, 12);
    `checkd(width_first, 11);
    foreach (width_2[n]) begin
      `checkd(width_2[n], 11);
      `checkd(width_used_2[n], 12);
      `checkd(width_func_2[n], 12);
    end
    `checkd(count_0, 1);
    `checkd(count_2, 7);
    `checkd(size, 3);
    `checkd(width_param_2[0], 0);
    `checkd(width_param_2[1], 12);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
