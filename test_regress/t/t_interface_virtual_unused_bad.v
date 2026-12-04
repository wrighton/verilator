// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

interface SubIf #(
    parameter int W = 1
) (
    input logic clk
);
endinterface

interface QBus;
  // Needed to elaborate the interface's type, so still reported
  logic [missing_inst.w-1:0] data;
  // A parameter value, needed to elaborate the instance, so still reported
  SubIf #(.W(missing_inst.pw)) u_sub (.clk(1'b0));
endinterface

// Elaborated by its instance, so still reported
interface PBus;
  SubIf u_sub (.clk(missing_inst.clk));
endinterface

module t;
  virtual QBus vif;
  virtual PBus pvif;
  PBus u_pbus ();
endmodule
