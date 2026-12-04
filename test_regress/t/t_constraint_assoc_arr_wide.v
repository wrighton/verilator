// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

class AssocIntegralWide;

  rand bit [31:0] assoc_array[bit[64:0]];
  rand bit [31:0] assoc_array_128[bit[128:0]];
  rand bit [31:0] assoc_array_2d[bit[64:0]][bit[128:0]];

  constraint valid_entries {
      assoc_array[65'd6] == 32'd8;
      assoc_array[65'h1FFFFFFFFFFFFFFFF] == 32'hDEADBEEF;

      assoc_array_128[129'd6] == 32'd16;
      assoc_array_128[129'h1FFFFFFFFFFFFFFFFFFFFFFFF] == 32'hCAFEBABE;

      assoc_array_2d[65'd6][129'd6] == 32'd32;
      assoc_array_2d[65'h1FFFFFFFFFFFFFFFF][129'h1FFFFFFFFFFFFFFFFFFFFFFFF] == 32'hBADF00D;
  }

  // Constructor to initialize arrays
  function new();
    assoc_array[65'd0] = 32'd0;
    assoc_array[65'd6] = 32'd0;
    assoc_array[65'h1FFFFFFFFFFFFFFFF] = 32'd0;

    assoc_array_128[129'd0] = 32'd0;
    assoc_array_128[129'd6] = 32'd0;
    assoc_array_128[129'h1FFFFFFFFFFFFFFFFFFFFFFFF] = 32'd0;

    assoc_array_2d[65'd6][129'd6] = 32'd0;
    assoc_array_2d[65'h1FFFFFFFFFFFFFFFF][129'h1FFFFFFFFFFFFFFFFFFFFFFFF] = 32'd0;
  endfunction

  // Self-check function to verify constraints
  function void self_check();
    if (assoc_array[65'd6] != 32'd8)
      $stop;
    if (assoc_array[65'h1FFFFFFFFFFFFFFFF] != 32'hDEADBEEF)
      $stop;

    if (assoc_array_128[129'd6] != 32'd16)
      $stop;
    if (assoc_array_128[129'h1FFFFFFFFFFFFFFFFFFFFFFFF] != 32'hCAFEBABE)
      $stop;

    if (assoc_array_2d[65'd6][129'd6] != 32'd32)
      $stop;
    if (assoc_array_2d[65'h1FFFFFFFFFFFFFFFF][129'h1FFFFFFFFFFFFFFFFFFFFFFFF] != 32'hBADF00D)
      $stop;
  endfunction

endclass

class AssocStringWide;

  rand bit [31:0] array_32[string];
  rand bit [31:0] array_64[string];
  rand bit [31:0] array_96[string];
  rand bit [31:0] array_128[string];

  constraint valid_entries {
    // <= 32 bits
    array_32["pv"] == 32'd10;
    // > 32 and <= 64 bits
    array_64["verilog"] == 32'd20;
    // > 32 and <= 64 bits
    array_96["verilator"] == 32'd30;
    // > 64 and <= 96 bits
    array_128["systemverilog"] == 32'd40;
  }

  function new();
    array_32["pv"] = 32'd0;
    array_64["verilog"] = 32'd0;
    array_96["verilator"] = 32'd0;
    array_128["systemverilog"] = 32'd0;
  endfunction

  function void self_check();
    if (array_32["pv"] != 32'd10) $stop;
    if (array_64["verilog"] != 32'd20) $stop;
    if (array_96["verilator"] != 32'd30) $stop;
    if (array_128["systemverilog"] != 32'd40) $stop;
  endfunction

endclass

typedef struct {rand bit [6:0] x;} long_elem_t;

class LongKeyObj;
  rand bit [6:0] x;
endclass

class AssocStringLong;

  rand bit [6:0] scalars[string];
  rand long_elem_t elems[string];
  rand bit [6:0] lengths[string];
  rand LongKeyObj objs[string];

  constraint valid_entries {
    foreach (scalars[k]) scalars[k] == 7'(k[k.len() - 1]);
    foreach (elems[k]) elems[k].x == 7'(k[k.len() - 1]);
    foreach (lengths[k]) lengths[k] == 7'(k.len());
    foreach (objs[k]) objs[k].x == 7'(k[k.len() - 1]);
  }

  function new();
    // Keys longer than 16 characters sharing their first 16
    scalars["abcdefghijklmnop_1"] = 7'd0;
    scalars["abcdefghijklmnop_2"] = 7'd0;
    scalars["abcdefghijklmnop"] = 7'd0;
    scalars["ab"] = 7'd0;
    elems["abcdefghijklmnop_1"] = '{x: 7'd0};
    elems["abcdefghijklmnop_2"] = '{x: 7'd0};
    // Keys of different lengths sharing their first 16 characters
    lengths["a"] = 7'd0;
    lengths["abcdefghijklmnop"] = 7'd0;
    lengths["abcdefghijklmnopq"] = 7'd0;
    objs["abcdefghijklmnop_1"] = new;
    objs["abcdefghijklmnop_2"] = new;
  endfunction

  function void self_check();
    foreach (scalars[k]) if (scalars[k] != 7'(k[k.len() - 1])) $stop;
    foreach (elems[k]) if (elems[k].x != 7'(k[k.len() - 1])) $stop;
    if (lengths.num() != 3) $stop;
    foreach (lengths[k]) if (lengths[k] != 7'(k.len())) $stop;
    foreach (objs[k]) if (objs[k].x != 7'(k[k.len() - 1])) $stop;
  endfunction

endclass

module t_constraint_assoc_arr_wide;

  AssocIntegralWide integral_wide;
  AssocStringWide string_wide;
  AssocStringLong string_long;

  int success;
  initial begin

    integral_wide = new();
    string_wide = new();

    success = integral_wide.randomize();
    if (success != 1) $stop;
    integral_wide.self_check();

    success = string_wide.randomize();
    if (success != 1) $stop;
    string_wide.self_check();

    string_long = new();
    success = string_long.randomize();
    if (success != 1) $stop;
    string_long.self_check();

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
