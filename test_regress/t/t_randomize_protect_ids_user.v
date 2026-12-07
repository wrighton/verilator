// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under --protect-ids, the strings of the design a constraint reads keep their text, though it
// is a name of the design, and a wide constant of a constraint keeps its value, also the keys
// of associative arrays and the arguments of functions it reads

class SecretText;
  rand int secret_len;
  rand bit [69:0] secret_wide;
  string secret_a;
  string secret_b;
  constraint c {
    secret_len == secret_a.len() + secret_b.len();
    secret_wide == 70'h20_0000_0000_0000_0005;
  }
  function void set();
    $sformat(secret_a, "%s", "secret_len");
    secret_b = "secret_wide";
  endfunction
endclass

class SecretVals;
  bit [3:0] secret_vals[2];
endclass

class SecretKeys;
  bit [3:0] secret_k;
  SecretVals secret_objs[string];
  int secret_counts[string];
  string secret_s = "secret_k";
  rand bit secret_cat;
  rand bit secret_cmp;
  rand bit [6:0] secret_x;
  rand bit [6:0] secret_y;
  rand bit [6:0] secret_z;
  function int secret_f(string name);
    return name == "secret_k" ? 3 : 4;
  endfunction
  constraint c {
    foreach (secret_objs["secret_k"].secret_vals[i]) {
      secret_x != 7'(secret_objs["secret_k"].secret_vals[i]);
    }
    secret_y == 7'(secret_counts["secret_k"]);
    secret_z == 7'(secret_f("secret_k"));
    secret_cat == ({secret_s, "secret_k"} == "secret_ksecret_k");
    secret_cmp == (secret_s.compare("secret_k") == 0);
  }
endclass

module t;
  initial begin
    automatic SecretText o = new;
    automatic SecretKeys keys = new;
    int randomize_result;
    o.set();
    randomize_result = o.randomize();
    `checkd(randomize_result, 1)
    `checks(o.secret_a, "secret_len")
    `checks(o.secret_b, "secret_wide")
    `checkd(o.secret_len, 21)
    `checkd(o.secret_wide, 70'h20_0000_0000_0000_0005)
    keys.secret_objs["secret_k"] = new;
    keys.secret_objs["secret_k"].secret_vals = '{4'd2, 4'd3};
    keys.secret_counts["secret_k"] = 11;
    repeat (5) begin
      randomize_result = keys.randomize();
      `checkd(randomize_result, 1)
      `checkd(keys.secret_x != 7'd2 && keys.secret_x != 7'd3, 1)
      `checkd(keys.secret_y, 11)
      `checkd(keys.secret_z, 3)
      `checkd(keys.secret_cat, 1)
      `checkd(keys.secret_cmp, 1)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
