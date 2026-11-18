// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

interface unsup_if;
  chandle s;
  event evq[$];
  event evd[];
  event evaq[$][2];
  event eaq[2][$];
  int aa[string];
endinterface

// Declared after the other, its members are reported first, by the names of the interfaces
interface other_unsup_if;
  chandle h;
  int am[string];
endinterface

module t;
  unsup_if uif ();
  virtual unsup_if vif = uif;
  other_unsup_if oif ();
  virtual other_unsup_if vof = oif;
  event e;

  initial begin
    vof.am["y"] = 2;
    vif.s = null;
    vof.h = null;
    vif.evq.push_back(e);
    vif.evd = new[1];
    vif.evaq.delete();
    vif.eaq[0].delete();
    vif.aa["x"] = 1;
    $finish;
  end
endmodule
