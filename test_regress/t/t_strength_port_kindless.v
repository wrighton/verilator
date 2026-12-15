// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%b exp='b%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The drivers of a port declared without a net type, which is a net of the default net type
// (IEEE 1800-2023 23.2.2.3), keep their strengths, as for a port declared as a wire. Each case
// connects a port of each kind to a net of its own and checks the net and the value the port
// reads, which collapse into one net (IEEE 1800-2023 23.3.3.7).

// Driving its input port, a cell reports ASSIGNIN; the port is coerced to inout (IEEE 1800-2023
// 23.3.3.1)
// verilator lint_off ASSIGNIN

// A weak gate on its pin, as in a pad cell
module cell_gate (
    input pad,
    input dv,
    output seen
);
  buf (weak0, weak1) g0 (pad, dv);
  assign seen = pad;
endmodule
module cell_gate_w (
    input wire pad,
    input dv,
    output seen
);
  buf (weak0, weak1) g0 (pad, dv);
  assign seen = pad;
endmodule

// A weak continuous assignment, and two weak gates
module cell_assign (
    input pad,
    input dv,
    output seen
);
  assign (weak0, weak1) pad = dv;
  assign seen = pad;
endmodule
module cell_two (
    input pad,
    input dv,
    output seen
);
  buf (weak0, weak1) g0 (pad, dv);
  not (weak0, weak1) g1 (pad, !dv);
  assign seen = pad;
endmodule

// A weak gate and a pull: the pull is stronger (IEEE 1800-2023 28.11)
module cell_pull (
    input pad,
    input dv,
    output seen
);
  buf (weak0, weak1) g0 (pad, dv);
  pullup (pad);
  assign seen = pad;
endmodule

// An output declared without a net type, driven weakly, on the pin of a cell
module leaf (
    output o,
    input dv
);
  buf (weak0, weak1) g0 (o, dv);
endmodule
module cell_leaf (
    input wire pad,
    input dv,
    output seen
);
  leaf l0 (
      .o(pad),
      .dv(dv)
  );
  assign seen = pad;
endmodule

// The pad cell of a probe detection pad, driven weakly low, through a pass-through port
module probe (
    input pad,
    output seen
);
  buf (weak0, weak1) p0 (pad, 1'b0);
  assign seen = pad;
endmodule
module tech (
    input logic en,
    output logic wm
);
  probe c0 (
      .pad(en),
      .seen(wm)
  );
endmodule

// Writers keeping the handling of a port without a net type, see Tri/Inout in Language
// Limitations: a value with an effect, where the effect is kept
module cell_effect (
    input pad,
    input dv,
    output seen,
    output bit called
);
  function automatic bit count(input bit v);
    called = 1'b1;
    return v;
  endfunction
  assign pad = 1'b0;
  assign (weak0, weak1) pad = count(dv);
  assign seen = pad;
endmodule

// The same, its value written through a hierarchical reference
module cell_effect_xref (
    input pad,
    input dv,
    output seen
);
  function automatic bit mark(input bit v);
    t.marked = 1'b1;
    return v;
  endfunction
  assign pad = 1'b0;
  assign (weak0, weak1) pad = mark(dv);
  assign seen = pad;
endmodule

// An interface with a weak driver on its port
interface ifc (
    input pad,
    input dv
);
  assign (weak0, weak1) pad = dv;
endinterface
// verilator lint_on ASSIGNIN

module t;
  logic d = 1'b0;
  logic dv = 1'b1;

  // Test: a strong driver of the net overrides the weak driver of the cell
  wire gk, gks, gw, gws;
  assign gk = d;
  assign gw = d;
  cell_gate u_gk (
      .pad(gk),
      .dv(dv),
      .seen(gks)
  );
  cell_gate_w u_gw (
      .pad(gw),
      .dv(dv),
      .seen(gws)
  );
  wire ak, aks, tk, tks, pk, pks, lk, lks;
  assign ak = d;
  assign tk = d;
  assign pk = d;
  assign lk = d;
  cell_assign u_ak (
      .pad(ak),
      .dv(dv),
      .seen(aks)
  );
  cell_two u_tk (
      .pad(tk),
      .dv(dv),
      .seen(tks)
  );
  cell_pull u_pk (
      .pad(pk),
      .dv(dv),
      .seen(pks)
  );
  cell_leaf u_lk (
      .pad(lk),
      .dv(dv),
      .seen(lks)
  );
  initial begin
    #1;
    `checkb({gk, gks, gw, gws}, 4'b0000);
    `checkb({ak, aks, tk, tks}, 4'b0000);
    `checkb({pk, pks, lk, lks}, 4'b0000);
    #9;
  end

  // Test: alone, the net takes the value of the weak driver
  wire nk, nks, nw, nws;
  cell_gate u_nk (
      .pad(nk),
      .dv(dv),
      .seen(nks)
  );
  cell_gate_w u_nw (
      .pad(nw),
      .dv(dv),
      .seen(nws)
  );
  initial begin
    #1;
    `checkb({nk, nks, nw, nws}, 4'b1111);
    #2;
    `checkb({nk, nks, nw, nws}, 4'b0000);
  end

  // Test: a pull of the net overrides the weak driver of the cell
  wire uk, uks, uw, uws, ul, uls;
  pulldown (uk);
  pulldown (uw);
  pulldown (ul);
  cell_gate u_uk (
      .pad(uk),
      .dv(dv),
      .seen(uks)
  );
  cell_gate_w u_uw (
      .pad(uw),
      .dv(dv),
      .seen(uws)
  );
  cell_leaf u_ul (
      .pad(ul),
      .dv(dv),
      .seen(uls)
  );
  initial begin
    #1;
    `checkb({uk, uks, uw, uws, ul, uls}, 6'b000000);
  end

  // Test: the pull of the cell overrides its weak gate, alone and against a strong driver
  wire qk, qks, rk, rks;
  assign rk = d;
  cell_pull u_qk (
      .pad(qk),
      .dv(dv),
      .seen(qks)
  );
  cell_pull u_rk (
      .pad(rk),
      .dv(dv),
      .seen(rks)
  );
  initial begin
    #1;
    `checkb({qk, qks, rk, rks}, 4'b1100);
    #2;
    `checkb({qk, qks, rk, rks}, 4'b1111);
  end

  // Test: the probe pad follows a strong driver, through the pass-through port, and is low
  // undriven
  logic pen = 1'b1;
  wire pe, pwm, pz, pzwm;
  assign pe = pen;
  tech u_pe (
      .en(pe),
      .wm(pwm)
  );
  tech u_pz (
      .en(pz),
      .wm(pzwm)
  );
  initial begin
    #1;
    `checkb({pe, pwm, pz, pzwm}, 4'b1100);
    pen = 1'b0;
    #1;
    `checkb({pe, pwm, pz, pzwm}, 4'b0000);
  end

  // Test: against the strong driver of a wired net (IEEE 1800-2023 28.12.4)
  wor wo;
  wand wa;
  wire wos, was;
  assign wo = 1'b0;
  assign wa = 1'b1;
  cell_gate u_wo (
      .pad(wo),
      .dv(1'b1),
      .seen(wos)
  );
  cell_gate u_wa (
      .pad(wa),
      .dv(1'b0),
      .seen(was)
  );
  initial begin
    #1;
    `checkb({wo, wos, wa, was}, 4'b0011);
  end

  // Test: the port of an interface
  wire fi;
  assign fi = d;
  ifc u_fi (
      .pad(fi),
      .dv(dv)
  );
  initial begin
    #1;
    `checkb(fi, 1'b0);
  end

  // Not checked, as not yet right for a port of either kind: a weak driver of the cell against
  // a weak driver of the other value of the net resolves to one of the values, not to x
  // (IEEE 1800-2023 28.12.2), the pull of a cell on its own port does not reach the net, and a
  // weak driver of a port connected to a select of a net does not keep its strength.

  // Test: a weak driver of a value with an effect keeps its effect. Its strength is not kept
  // (see Tri/Inout in Language Limitations), so the value of the net is not checked.
  wire ek, eks;
  bit ecalled;
  cell_effect u_ek (
      .pad(ek),
      .dv(dv),
      .seen(eks),
      .called(ecalled)
  );
  bit marked = 1'b0;
  wire xk, xks;
  cell_effect_xref u_xk (
      .pad(xk),
      .dv(dv),
      .seen(xks)
  );
  initial begin
    #1;
    `checkb(ecalled, 1'b1);
    `checkb(marked, 1'b1);
  end

  initial begin
    #2;
    d = 1'b1;
    dv = 1'b0;
    #1;
    `checkb({gk, gks, gw, gws}, 4'b1111);
    `checkb({ak, aks, tk, tks}, 4'b1111);
    `checkb({pk, pks, lk, lks}, 4'b1111);
    #7;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
