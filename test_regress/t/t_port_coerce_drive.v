// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A net and the net port it connects to are one net (IEEE 1800-2023 23.3.3.7), so without a driver
// of its own the net takes what an instance writes to its input port

// verilator lint_off ASSIGNIN
// verilator lint_off ASCRANGE

interface IfcNb #(
    int W = 4
) (
    input logic clk,
    input logic [W-1:0] a
);
  clocking cb @(posedge clk);
    output a;
  endclocking
  task wr(input logic [W-1:0] value);
    a <= value;
  endtask
endinterface

// The same, but written with blocking assignments
interface IfcBlk #(
    int W = 4
) (
    input logic [W-1:0] a
);
endinterface

interface IfcVar (
    input var logic [3:0] a
);
endinterface

class Driver;
  virtual IfcNb vif;
  function new(virtual IfcNb vif);
    this.vif = vif;
  endfunction
  task run(logic [3:0] value);
    vif.a <= value;
  endtask
endclass

module src_mod (
    output logic [3:0] o
);
  initial o = 4'h6;
endmodule

// Passes its input on to the port of an interface
module sub_in (
    input logic clk,
    input logic [3:0] ain
);
  IfcNb ifc (
      .clk,
      .a(ain)
  );
endmodule

// The net is an output of the module, and nothing in the module drives it
module sub_out (
    input logic clk,
    output wire [3:0] o
);
  IfcNb ifc (
      .clk,
      .a(o)
  );
endmodule

`unconnected_drive pull1
module pulled;
  IfcBlk ifc (.a());
endmodule
`nounconnected_drive

// Two pairs of inputs, which nothing in the design drives, and two pairs of outputs
module dut_mod (
    input logic clk,
    input logic [1:0][1:0] din,
    output logic [1:0][1:0] dout
);
  always_ff @(posedge clk) dout <= ~din;
endmodule

// Bound into dut_mod, connected to its ports by their names
module bind_mod (
    input logic clk
);
  for (genvar g = 0; g < 2; ++g) begin : gen_a
    IfcNb #(2) ifc_nb (clk, dut_mod.din[g]);
    IfcBlk #(2) ifc_blk (dut_mod.dout[g]);
  end
endmodule
bind dut_mod bind_mod bound (.clk);

module t (
    input tin
);
  logic clk = 0;
  always #5 clk = ~clk;

  // Written ain a virtual interface, class, clocking block, task or name
  wire [3:0] w_vif, w_vif_blk, w_class, w_cb, w_mixed, w_task, w_name;
  IfcNb i_vif (clk, w_vif);
  IfcBlk i_vif_blk (w_vif_blk);
  IfcNb i_class (clk, w_class);
  IfcNb i_cb (clk, w_cb);
  IfcNb i_mixed (clk, w_mixed);
  wire [1:0][1:0] w_dout;
  dut_mod dut (.clk, .din(), .dout(w_dout));
  pulled u_pull ();
  IfcNb i_task (clk, w_task);
  IfcBlk i_name (w_name);

  // Connected to parts of nets
  wire [6:0] w_packed;
  wire [2:0][4:0][3:0] w_packed2;
  wire [0:11] w_asc;
  wire [3:0] w_unpacked[3];
  IfcNb #(1) i_bit (clk, w_packed[5]);
  IfcNb #(2) i_bits (clk, w_packed[2:1]);
  IfcNb i_packed2 (clk, w_packed2[1][3]);
  IfcNb i_asc (clk, w_asc[5:8]);
  IfcNb i_unpacked (clk, w_unpacked[1]);

  // Each of an array of interfaces has its own bit, and parts of one net that don't overlap
  wire [2:0] w_row;
  IfcNb #(1) i_row[2:0] (clk, w_row);
  wire [7:0] w_halves;
  IfcNb i_hi (clk, w_halves[7:4]);
  IfcNb i_lo (clk, w_halves[3:0]);

  // Through the ports of other modules
  wire [3:0] w_sub_in, w_sub_out;
  sub_in u_sub_in (.clk, .ain(w_sub_in));
  sub_in u_open (.clk, .ain());
  sub_out u_sub_out (.clk, .o(w_sub_out));

  // Forced elsewhere, which is no driver
  wire [3:0] w_forced;
  IfcNb i_forced (clk, w_forced);

  // Not connected
  IfcNb i_open (.clk, .a());

  // Other drivers, which win or are left alone
  wire [3:0] w_driven;
  src_mod u_src (w_driven);
  IfcBlk i_driven (w_driven);
  tri0 [3:0] w_tri0;
  IfcBlk i_tri0 (w_tri0);
  tri1 [3:0] w_tri1;
  IfcBlk i_tri1 (w_tri1);
  wire w_pulled;
  pullup (w_pulled);
  IfcBlk #(1) i_pulled (w_pulled);
  logic [3:0] var_a = 4'h9;
  IfcBlk i_variable (var_a);
  wire [5:0] w_var_port;
  IfcVar i_var_port (w_var_port[4:1]);
  wire [5:0] w_public  /*verilator public_flat_rw*/;
  IfcBlk i_public (w_public[4:1]);
  IfcBlk #(1) i_top (tin);
  logic [1:0] idx = 2'd2;
  wire [3:0] w_indexed;
  IfcBlk #(1) i_indexed (w_indexed[idx]);
  IfcBlk i_constant (4'h3);

  // Parts that overlap in bits 3 and 4
  wire [7:0] w_shared;
  IfcBlk #(5) i_low (w_shared[4:0]);
  IfcBlk #(5) i_high (w_shared[7:3]);

  task automatic tick;
    @(posedge clk);
    #1;
  endtask

  initial begin
    virtual IfcNb v;
    virtual IfcBlk vb;
    Driver drv;
    tick;
    for (int n = 1; n < 5; ++n) begin
      v = i_vif;
      v.a <= 4'(n);
      vb = i_vif_blk;
      vb.a = 4'(n + 1);
      drv = new(i_class);
      drv.run(4'(n + 2));
      i_cb.cb.a <= 4'(n + 3);
      if (n % 2 == 1) i_mixed.cb.a <= 4'(n + 4);
      else i_mixed.a <= 4'(n + 4);
      dut.bound.gen_a[0].ifc_nb.a <= 2'(n);
      dut.bound.gen_a[1].ifc_nb.a <= 2'(n + 1);
      dut.bound.gen_a[1].ifc_blk.a = 2'(n + 2);
      u_pull.ifc.a = 4'(n);
      i_task.wr(4'(n + 5));
      t.i_name.a = 4'(n + 6);
      i_bit.a <= n[0];
      i_bits.a <= n[1:0];
      i_packed2.a <= 4'(n + 7);
      i_asc.a <= 4'(n + 8);
      i_unpacked.a <= 4'(n + 9);
      i_row[0].a <= n[0];
      i_row[1].a <= n[1];
      i_row[2].a <= n[2];
      i_hi.a <= 4'(n + 10);
      i_lo.a <= 4'(n + 1);
      u_sub_in.ifc.a <= 4'(n + 2);
      u_open.ifc.a <= 4'(n + 5);
      u_sub_out.ifc.a <= 4'(n + 3);
      i_forced.a <= 4'(n + 4);
      i_open.a <= 4'(n + 5);
      u_src.o = 4'(n + 7);
      i_driven.a = 4'(n);
      i_tri0.a = 4'hf;
      i_tri1.a = 4'h0;
      i_pulled.a = 1'b0;
      i_variable.a = 4'(n);
      i_var_port.a = 4'(n);
      i_public.a = 4'(n);
      i_top.a = 1'b1;
      i_indexed.a = 1'b1;
      i_constant.a = 4'(n);
      i_low.a = 5'(n);
      i_high.a = 5'(n);
      tick;
      tick;
      `checkh(w_vif, 4'(n));
      `checkh(w_vif_blk, 4'(n + 1));
      `checkh(w_class, 4'(n + 2));
      `checkh(w_cb, 4'(n + 3));
      `checkh(w_mixed, 4'(n + 4));
      `checkh(w_task, 4'(n + 5));
      `checkh(w_name, 4'(n + 6));

      // Parts, whose neighbours nothing drives
      `checkh(w_packed[5], n[0]);
      `checkh(w_packed[2:1], n[1:0]);
      `checkh(w_packed[4:3] === 2'b11 || w_packed[6] === 1'b1 || w_packed[0] === 1'b1, 1'b0);
      `checkh(w_packed2[1][3], 4'(n + 7));
      foreach (w_packed2[i, j]) begin
        if (i != 1 || j != 3) `checkh(w_packed2[i][j] === 4'(n + 7), 1'b0);
      end
      `checkh(w_asc[5:8], 4'(n + 8));
      `checkh(w_asc[1:4] === 4'(n + 8), 1'b0);
      `checkh(w_unpacked[1], 4'(n + 9));
      `checkh(w_unpacked[0] === 4'(n + 9) || w_unpacked[2] === 4'(n + 9), 1'b0);
      `checkh(w_row, 3'(n));
      `checkh(w_halves, {4'(n + 10), 4'(n + 1)});

      // Through other modules
      `checkh(w_sub_in, 4'(n + 2));
      `checkh(u_open.ain, 4'(n + 5));
      `checkh(w_sub_out, 4'(n + 3));
      `checkh(i_open.a, 4'(n + 5));
      `checkh(dut.din, {2'(n + 1), 2'(n)});
      `checkh(w_dout, ~{2'(n + 1), 2'(n)});

      // Under a force, and after it
      `checkh(w_forced, 4'(n + 4));
      force w_forced = 4'hd;
      #1;
      `checkh(w_forced, 4'hd);
      release w_forced;

      // The net has another driver, or isn't one, or what is written isn't one
      `checkh(w_driven, 4'(n + 7));
      `checkh(w_tri0, 4'h0);
      `checkh(w_tri1, 4'hf);
      `checkh(w_pulled, 1'b1);
      `checkh(var_a, 4'h9);
      `checkh(w_var_port[4:1] === 4'(n), 1'b0);
      `checkh(w_indexed[2] === 1'b1, 1'b0);
      `checkh(w_public[4:1] === 4'(n), 1'b0);
      // No value is asked where two ports write one net, of the constant, of the port that
      // unconnected_drive pulls, and of 'tin', which is to stay an input
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
