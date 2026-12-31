// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Combinational logic reading a member of a nested interface through a virtual interface follows
// writes through that virtual interface, through others, and to the instance itself

interface leaf_if;
  logic [7:0] data = 0;
  function automatic logic [7:0] get();
    return data;
  endfunction
endinterface

interface mid_if;
  leaf_if leaf ();
  logic [7:0] other = 0;
endinterface

interface top_if;
  mid_if mid ();
endinterface

// These reach others through virtual interfaces
interface holder_if;
  logic [7:0] own = 0;
  virtual mid_if mid;
endinterface

interface array_if;
  logic [7:0] own = 0;
  virtual leaf_if leafs[2];
endinterface

class Holder;
  virtual top_if vif;
endclass

module t;
  top_if inst0 ();
  top_if inst1 ();
  holder_if holder ();
  array_if array ();

  // Read through these
  virtual top_if vif_top = inst0;
  virtual mid_if vif_mid = inst0.mid;
  virtual top_if vifs[2];
  virtual top_if vif_arg = inst0;  // Not read otherwise
  virtual holder_if vif_holder = holder;
  virtual array_if vif_array = array;
  Holder object;
  int index = 0;

  // Written through these
  virtual top_if wr_top;
  virtual mid_if wr_mid;
  virtual leaf_if wr_leaf;
  virtual holder_if wr_holder;
  virtual array_if wr_array;

  initial begin
    vifs[0] = inst0;
    vifs[1] = inst1;
    array.leafs[0] = inst1.mid.leaf;
    array.leafs[1] = inst0.mid.leaf;
    holder.mid = inst0.mid;
    object = new;
    object.vif = inst0;
  end

  function automatic logic [7:0] get_arg(input virtual top_if vif);
    return vif.mid.leaf.data;
  endfunction

  logic [7:0] by_one;
  logic [7:0] by_two;
  logic [7:0] by_assign;
  logic [7:0] by_array;
  logic [7:0] by_arg;
  logic [7:0] by_method;
  logic [7:0] by_object;
  logic [7:0] by_vif_array;
  logic [7:0] by_vif_mid;
  logic [7:0] direct;
  always_comb by_one = vif_mid.leaf.data + 1;
  always_comb by_two = vif_top.mid.leaf.data + 2;
  assign by_assign = vif_top.mid.leaf.data ^ vif_top.mid.other;
  always_comb by_array = vifs[index] == null ? 0 : vifs[index].mid.leaf.data + 3;
  always_comb by_arg = get_arg(vif_arg) + 4;
  always_comb by_method = vif_top.mid.leaf.get() + 5;
  always_comb by_object = object == null ? 0 : object.vif.mid.leaf.data + 6;
  always_comb by_vif_array = vif_array.leafs[1] == null ? 0 : vif_array.leafs[1].data + 7;
  always_comb by_vif_mid = vif_holder.mid == null ? 0 : vif_holder.mid.leaf.data + 8;
  always_comb direct = inst0.mid.leaf.data + 9;

  // Each on its own, as another write in the time step would hide that one is missed
  task automatic check(input logic [7:0] data, input logic [7:0] data1, input logic [7:0] other);
    #1;
    `checkh(by_one, data + 8'd1);
    `checkh(by_two, data + 8'd2);
    `checkh(by_assign, data ^ other);
    `checkh(by_array, (index == 0 ? data : data1) + 8'd3);
    `checkh(by_arg, data + 8'd4);
    `checkh(by_method, data + 8'd5);
    `checkh(by_object, data + 8'd6);
    `checkh(by_vif_array, data + 8'd7);
    `checkh(by_vif_mid, data + 8'd8);
    `checkh(direct, data + 8'd9);
    #1;
  endtask

  initial begin
    #1;
    // Through the virtual interface that is read
    vif_top.mid.leaf.data = 8'h11;
    check(8'h11, 0, 0);
    vif_mid.leaf.data = 8'h12;
    check(8'h12, 0, 0);
    // Through others
    wr_top = inst0;
    wr_top.mid.leaf.data = 8'h21;
    check(8'h21, 0, 0);
    wr_mid = inst0.mid;
    wr_mid.leaf.data = 8'h22;
    check(8'h22, 0, 0);
    wr_leaf = inst0.mid.leaf;
    wr_leaf.data = 8'h23;
    check(8'h23, 0, 0);
    // Without selecting an instance anew
    wr_top.mid.leaf.data = 8'h26;
    check(8'h26, 0, 0);
    wr_leaf.data = 8'h23;
    check(8'h23, 0, 0);
    wr_mid.other = 8'h24;
    check(8'h23, 0, 8'h24);
    wr_mid.leaf.data <= 8'h25;
    check(8'h25, 0, 8'h24);
    // To the instance
    inst0.mid.leaf.data = 8'h31;
    check(8'h31, 0, 8'h24);
    // Through an array of virtual interfaces, to either instance
    vifs[1].mid.leaf.data = 8'h41;
    check(8'h31, 8'h41, 8'h24);
    vifs[0].mid.leaf.data = 8'h42;
    check(8'h42, 8'h41, 8'h24);
    index = 1;
    check(8'h42, 8'h41, 8'h24);
    wr_top = inst1;
    wr_top.mid.leaf.data = 8'h43;
    check(8'h42, 8'h43, 8'h24);
    index = 0;
    check(8'h42, 8'h43, 8'h24);
    // Through virtual interfaces in an interface
    wr_holder = holder;
    wr_holder.own = 1;
    wr_array = array;
    wr_array.own = 1;
    check(8'h42, 8'h43, 8'h24);
    wr_array.leafs[1].data = 8'h51;
    check(8'h51, 8'h43, 8'h24);
    wr_holder.mid.leaf.data = 8'h52;
    check(8'h52, 8'h43, 8'h24);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
