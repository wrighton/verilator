// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A procedural continuous assignment may read a non-static class property through a handle in a
// static variable, but not write one (IEEE 1800-2023 6.21)

module t;
  int ok_rd;
  int ok_frc;
  int arr[4];

  class Cls;
    int m_val;
    task assign_member;
      // verilator lint_off IEEEMAYDEPRECATE
      assign ok_rd = m_val + 1;  // <--- Error: read of this object's property
      assign ok_rd = this.m_val;  // <--- Error: read of this object's property
      assign m_val = 1;  // <--- Error: write of a non-static property
      // verilator lint_on IEEEMAYDEPRECATE
    endtask
  endclass

  Cls c;
  task automatic assign_local;
    Cls lc = c;
    // verilator lint_off IEEEMAYDEPRECATE
    assign ok_rd = lc.m_val;  // <--- Error: read through an automatic handle
    // verilator lint_on IEEEMAYDEPRECATE
  endtask
  initial begin
    c = new;
    // verilator lint_off IEEEMAYDEPRECATE
    assign ok_rd = c.m_val;  // OK: read through a handle in a static variable
    deassign ok_rd;
    assign c.m_val = 1;  // <--- Error: write of a non-static property
    assign arr[c.m_val % 4] = 1;  // <--- Error: read in the target
    // verilator lint_on IEEEMAYDEPRECATE
    force ok_frc = c.m_val;  // OK: read of a non-static property
    release ok_frc;
  end
endmodule
