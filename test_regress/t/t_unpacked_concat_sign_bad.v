// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  class Base;
  endclass
  class Der extends Base;
  endclass
  interface class Ifc;
  endclass
  class Impl implements Ifc;
  endclass
  Base bq[$];
  Der dq[$];
  Ifc fq[$];
  Impl iq[$];
  initial begin
    // A base class element is not assigned to a derived class element (IEEE 1800-2023 8.16)
    dq = {bq};
    // Nor an interface class element to an element of a class implementing it (IEEE 1800-2023
    // 8.26)
    iq = {fq};
  end
endmodule
