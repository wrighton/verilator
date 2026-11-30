// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int p_var;
  program p_var;
  endprogram
  program p_task;
  endprogram
  task p_task;
  endtask
  program p_dup;
  endprogram
  program p_dup;
  endprogram
  ifc u_ifc ();
endmodule

interface ifc;
  logic p_sig;
  program p_sig;
  endprogram
endinterface
