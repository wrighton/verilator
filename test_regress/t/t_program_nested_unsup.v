// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  program p_ports (input logic a);
  endprogram
  program p_params #(parameter int P = 1);
  endprogram
  program p_timeunit;
    timeunit 1ns;
  endprogram
  program p_inst;
  endprogram
  p_inst u_inst ();
endmodule

interface ifc;
  program p_ports (input logic a);
  endprogram
endinterface
