// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A chandle may only be assigned a chandle or null (IEEE 1800-2023 6.14)

typedef chandle ch_t;

typedef struct {
  chandle c;
  int k;
} s_t;

class Cls;
  chandle m;
  function new(chandle x = null);
    m = x;
  endfunction
endclass

module t;
  // Legal uses
  import "DPI-C" function chandle mk(input chandle x);
  function automatic chandle pass(input chandle x);
    return x;
  endfunction
  localparam ch_t PNull = null;
  task automatic take_null(input chandle x = null, input ch_t y = PNull);
  endtask
  initial begin
    chandle c;
    chandle d;
    bit b;
    c = null;
    d = c;
    d = mk(c);
    d = pass(null);
    d = ch_t'(0);
    d = PNull;
    b = (c == d) || (c != null) || (c === d) || (c !== null);
    if (d) b = 1;
    take_null();
  end
  initial begin
    Cls o;
    o = new(null);
    o = new;
  end

  // Illegal uses
  function automatic chandle ret_int();
    return 9;  // BAD
  endfunction
  localparam ch_t PInt = 7;  // BAD
  chandle h_init = 5;  // BAD
  task automatic take_int(input chandle x = 8);  // BAD
  endtask
  task automatic set_int(output longint v);
    v = 1;
  endtask
  initial begin
    chandle h;
    int i;
    i = 2;
    h = 0;  // BAD
    h = i;  // BAD
    h = 64'h1234;  // BAD
    h = pass(i);  // BAD
    h = '0;  // BAD
    set_int(h);  // BAD
    take_int();
    take_int();
  end
  initial begin
    chandle h;
    logic [6:0] l;
    l = 7'h11;
    h <= l;  // BAD
  end
  initial begin
    chandle h;
    real r;
    r = 1.5;
    h = r;  // BAD
  end
  initial begin
    chandle a[2];
    chandle m[int];
    ch_t t;
    s_t s;
    int i;
    i = 2;
    t = i;  // BAD
    a[1] = i;  // BAD
    a = '{0, 1};  // BAD
    m[1] = 0;  // BAD
    s.c = 6;  // BAD
  end
  typedef enum bit [63:0] {
    E_ZERO,
    E_ONE
  } e_t;
  task automatic put_enum(inout e_t x);
  endtask
  initial begin
    chandle h;
    h = null;
    put_enum(h);  // BAD
  end
  initial begin
    chandle h;
    string str;
    str = "x";
    h = str;  // BAD
  end
  typedef real real_t;
  typedef string str_t;
  task automatic get_real(output real v);
    v = 1.5;
  endtask
  function automatic void upd_real(inout real_t v);
  endfunction
  task automatic get_str(output string v);
    v = "s";
  endtask
  import "DPI-C" function void dpi_str(output string v);
  class StrCls;
    task upd(inout str_t v);
    endtask
  endclass
  initial begin
    chandle h;
    ch_t t;
    StrCls o;
    o = new;
    get_real(h);  // BAD
    upd_real(t);  // BAD
    get_str(h);  // BAD
    dpi_str(h);  // BAD
    o.upd(t);  // BAD
  end
endmodule
