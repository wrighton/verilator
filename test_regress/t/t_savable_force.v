// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Forces by the design and by the VPI hold after a save and restore (--savable)

// verilator lint_off IEEEMAYDEPRECATE
module t (
    input clk
);
  import "DPI-C" context function void vpi_force(
    string name,
    string hex
  );
  import "DPI-C" context function void vpi_release(string name);

  integer cyc = 0;
  logic [6:0] src = 7'h10;
  logic [6:0] vec = 7'h01;
  logic [94:0] wide = 95'h02;
  logic [6:0] arr[3:1];
  real rl = 1.5;
  wire [6:0] net = vec;
  logic [6:0] vpi_vec  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h03;
  logic [94:0] vpi_arr[1:0]  /*verilator public_flat_rw*/  /*verilator forceable*/;
  logic [6:0] assigned = 7'h04;

  function automatic logic [6:0] plus1(logic [6:0] value);
    return value + 7'h1;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      foreach (arr[i]) arr[i] = 7'h20 + i[6:0];
      foreach (vpi_arr[i]) vpi_arr[i] = 95'h30 + 95'(i);
      force vec = src;
      force net = plus1(src);
      force wide[90:60] = {24'h123456, src};
      force arr[2] = src ^ 7'h7f;
      force arr[3][5:2] = src[3:0] + 4'h9;
      force rl = 3.25;
      assign assigned = src;
      vpi_force($sformatf("%m.vpi_vec"), "2a");
      vpi_force($sformatf("%m.vpi_arr[0][70:4]"), "5a5a5a5a5a5a5a5a5");
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 70) begin
      // The save and restore is before
      check(7'h10);
      src = 7'h17;
    end
    else if (cyc == 71) begin
      check(7'h17);
      vec = 7'h00;
      wide = '0;
      arr[1] = 7'h00;
      arr[2] = 7'h00;
      arr[3] = 7'h00;
      release vec;
      release net;
      release wide[90:60];
      release arr[2];
      release arr[3][5:2];
      release rl;
      deassign assigned;
      vpi_release($sformatf("%m.vpi_vec"));
      vpi_release($sformatf("%m.vpi_arr[0][70:4]"));
    end
    else if (cyc == 72) begin
      // The variables keep the values they had
      check(7'h17);
      vec = 7'h41;
      wide = 95'h42;
      foreach (arr[i]) arr[i] = 7'h43;
      rl = 4.5;
      assigned = 7'h45;
      vpi_vec = 7'h46;
      foreach (vpi_arr[i]) vpi_arr[i] = 95'h47;
    end
    else if (cyc == 73) begin
      `checkh(vec, 7'h41);
      `checkh(net, 7'h41);
      `checkh(wide, 95'h42);
      foreach (arr[i]) `checkh(arr[i], 7'h43);
      `checkh(rl == 4.5, 1'b1);
      `checkh(assigned, 7'h45);
      `checkh(vpi_vec, 7'h46);
      foreach (vpi_arr[i]) `checkh(vpi_arr[i], 95'h47);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  task automatic check(logic [6:0] exp_src);
    `checkh(vec, exp_src);
    `checkh(wide[90:60], {24'h123456, exp_src});
    `checkh(arr[2], exp_src ^ 7'h7f);
    `checkh(arr[3][5:2], exp_src[3:0] + 4'h9);
    `checkh(rl == 3.25, 1'b1);
    `checkh(vpi_vec, 7'h2a);
    `checkh(vpi_arr[0], {24'h0, 67'h5a5a5a5a5a5a5a5a5, 4'h0});
    if (cyc <= 71) begin  // Else released
      `checkh(net, exp_src + 7'h1);
      `checkh(assigned, exp_src);
    end
  endtask
endmodule
