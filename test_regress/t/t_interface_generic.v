// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2025 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  int v;
endinterface

interface inf2;
  int k;
  modport mp(output k);
endinterface

class Cls #(
    parameter int W = 1
);
  typedef logic [W-1:0] T;
endclass

module GenericModule (
    interface a,
    interface b
);
  initial begin
    #1;
    b.k = a.v + 2;
  end
endmodule

module Wrapper (
    interface c,
    interface d
);
  GenericModule genericModule (
      c,
      d
  );
endmodule

// A parameter whose type is a class member type precedes the generic ports
module ClassParamModule #(
    parameter Cls#(7)::T P = 5
) (
    interface a,
    interface b
);
  initial begin
    #1;
    b.k = a.v + int'(P);
  end
endmodule

// A port whose type is a class member type precedes a generic port
module ClassPortModule (
    input Cls#(7)::T x,
    interface b
);
  initial begin
    #1;
    b.k = int'(x) + 1;
  end
endmodule

module t;
  ifc inf_inst ();
  inf2 inf_inst2 ();
  GenericModule genericModule (
      inf_inst,
      inf_inst2
  );
  // Same interface types again, connected through a modport
  ifc inf_inst3 ();
  inf2 inf_inst4 ();
  GenericModule genericModule2 (
      inf_inst3,
      inf_inst4.mp
  );
  // Same interface types again, forwarded through generic ports
  ifc inf_inst5 ();
  inf2 inf_inst6 ();
  Wrapper wrapper (
      inf_inst5,
      inf_inst6
  );
  // Same interface types again, from a generate loop
  ifc gen_a[3] ();
  inf2 gen_b[3] ();
  for (genvar i = 0; i < 3; ++i) begin : gen_loop
    GenericModule genericModule (
        gen_a[i],
        gen_b[i]
    );
  end
  // Class member type as a parameter type, instantiated twice
  ifc cls_a1 ();
  inf2 cls_b1 ();
  ClassParamModule classParam1 (
      cls_a1,
      cls_b1
  );
  ifc cls_a2 ();
  inf2 cls_b2 ();
  ClassParamModule classParam2 (
      cls_a2,
      cls_b2
  );
  // Class member type as a port type, instantiated twice
  inf2 clsport_b1 ();
  ClassPortModule classPort1 (
      7'd91,
      clsport_b1
  );
  inf2 clsport_b2 ();
  ClassPortModule classPort2 (
      7'd101,
      clsport_b2
  );
  initial begin
    inf_inst.v = 7;
    inf_inst3.v = 17;
    inf_inst5.v = 27;
    gen_a[0].v = 37;
    gen_a[1].v = 47;
    gen_a[2].v = 57;
    cls_a1.v = 67;
    cls_a2.v = 77;
    #2;
    `checkd(inf_inst2.k, 9);
    `checkd(inf_inst4.k, 19);
    `checkd(inf_inst6.k, 29);
    `checkd(gen_b[0].k, 39);
    `checkd(gen_b[1].k, 49);
    `checkd(gen_b[2].k, 59);
    `checkd(cls_b1.k, 72);
    `checkd(cls_b2.k, 82);
    `checkd(clsport_b1.k, 92);
    `checkd(clsport_b2.k, 102);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
