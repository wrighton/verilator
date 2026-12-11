// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Dynamic waits whose conditions call virtual methods, whose overrides write what triggers read:
// a variable read by one trigger and by many, a package variable, and a member of an interface
// written through a virtual interface, waited on from a class task

package pkg;
  int g = 0;
endpackage

interface ifc;
  int d;
endinterface

class Base;
  virtual function bit check(bit go);
    return go;
  endfunction
  virtual function bit ready();
    return 0;
  endfunction
  virtual function bit changed();
    return 0;
  endfunction
endclass

class Derived extends Base;
  virtual ifc vif;
  int n_ready = 0;
  int n_changed = 0;
  virtual function bit check(bit go);
    if (go) t.value = 7;
    return 0;
  endfunction
  virtual function bit ready();
    ++n_ready;
    if (n_ready == 2) pkg::g = 11;
    return n_ready >= 3;
  endfunction
  virtual function bit changed();
    ++n_changed;
    if (n_changed == 2) vif.d = 11;
    return n_changed >= 3;
  endfunction
endclass

class Waiter;
  task wait_changed(Base b);
    // verilator lint_off SIDEEFFECT
    @(b.changed());
    // verilator lint_on SIDEEFFECT
  endtask
endclass

module t;
  ifc i ();
  bit go = 0;
  int value = 0;
  int n_value = 0;
  int n_many[300];
  int n_g = 0;
  int n_d = 0;
  bit ready_done = 0;
  bit changed_done = 0;
  always @(value + 17)++n_value;
  for (genvar k = 0; k < 300; ++k) begin : gen_many
    always @(value + (k + 18))++n_many[k];
  end
  always @(pkg::g + 7)++n_g;
  always @(i.d + 7)++n_d;

  initial begin
    automatic Base b;
    automatic Derived d = new;
    b = d;
    // verilator lint_off SIDEEFFECT
    wait (b.check(go));
    // verilator lint_on SIDEEFFECT
    `stop;
  end
  initial begin
    automatic Base b;
    automatic Derived d = new;
    b = d;
    #1;
    // verilator lint_off SIDEEFFECT
    wait (b.ready());
    // verilator lint_on SIDEEFFECT
    ready_done = 1;
  end
  initial begin
    automatic Base b;
    automatic Derived d = new;
    automatic Waiter w = new;
    d.vif = i;
    b = d;
    #1 w.wait_changed(b);
    changed_done = 1;
  end

  initial begin
    #2 go = 1;
    #8;
    `checkd(value, 7);
    `checkd(n_value, 1);
    foreach (n_many[k]) `checkd(n_many[k], 1);
    `checkd(pkg::g, 11);
    `checkd(n_g, 1);
    `checkd(ready_done, 1);
    `checkd(i.d, 11);
    `checkd(n_d, 1);
    `checkd(changed_done, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
