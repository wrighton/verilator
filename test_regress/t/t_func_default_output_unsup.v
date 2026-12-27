// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int a;
  int arr[2];
  task automatic t_pattern(output int o[2] = '{a, a});
    o = '{1, 2};
  endtask
  task automatic t_converted(output int o[$] = arr);
    o = '{1, 2};
  endtask
  task automatic t_empty(output int o[$] = '{});
    o = '{1};
  endtask
  bit [7:0] b1, b2;
  // verilator lint_off WIDTHTRUNC
  task automatic t_cat(output bit [3:0] o = {b1, b2});
    o = 4'h5;
  endtask
  // verilator lint_on WIDTHTRUNC
  int idx;
  task automatic t_index(output int o = arr[idx]);
    o = 1;
  endtask
  function automatic int next_idx();
    return 1;
  endfunction
  task automatic t_side(output int o = arr[next_idx()]);
    o = 1;
  endtask
  string str;
  task automatic t_char(output byte o = str[0]);
    o = "a";
  endtask
  task automatic t_formal(output int o1 = a, output int o2 = o1);
    o1 = 1;
    o2 = 2;
  endtask
  byte bq[$];
  task automatic t_type(output int o[$] = bq);
    o = '{1};
  endtask
  bit [7:0] w;
  // verilator lint_off SELRANGE
  // verilator lint_off WIDTHTRUNC
  task automatic t_range(output bit [1:0] o = w[9:6]);
    o = 2'b01;
  endtask
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on SELRANGE
  initial begin
    t_pattern();
    t_converted();
    t_empty();
    t_cat();
    t_index();
    t_side();
    t_char();
    t_formal();
    t_type();
    t_range();
  end
endmodule

class Base;
  int m;
  virtual task automatic tt(output int o = m);
    o = 1;
  endtask
endclass
class Derived extends Base;
  virtual task automatic tt(output int o = m);
    super.tt();
    o = 2;
  endtask
endclass
