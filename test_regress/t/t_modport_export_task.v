// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

interface bus_if;
  logic [7:0] data;
  logic [7:0] result;
  int q[$];
  int sum;

  modport provider(
      output data,
      output result,
      export task send(input logic [7:0] val),
      export task accumulate(input logic [7:0] a, input logic [7:0] b),
      export task add_items(input int n),
      export function int doubled_sum()
  );

  modport consumer(
      input data,
      input result,
      import task send(input logic [7:0] val),
      import task accumulate(input logic [7:0] a, input logic [7:0] b),
      import task add_items(input int n),
      import function int doubled_sum()
  );

  // Has its own unnamed block
  task clear();
    foreach (q[i]) q[i] = 0;
  endtask
endinterface

module driver (
    bus_if.provider port
);
  task port.send(input logic [7:0] val);
    port.data = val;
    port.result = val + 8'h01;
  endtask

  task port.accumulate(input logic [7:0] a, input logic [7:0] b);
    port.data = a;
    port.result = a + b;
  endtask

  // Body with its own declarations and blocks
  task port.add_items(input int n);
    int items[$];
    items.push_back(n);
    items.push_back(n + 1);
    foreach (items[i]) begin : named_blk
      int item;
      item = items[i];
      port.q.push_back(item);
    end
    foreach (port.q[i]) port.sum += port.q[i];
  endtask

  function int port.doubled_sum();
    return port.q.sum() with (item * 2);
  endfunction
endmodule

// Body with a declaration, defined before the interface is seen
interface cnt_if;
  int n;
  modport provider(output n, export task inc());
  modport consumer(input n, import task inc());
endinterface

module counter (
    cnt_if.provider port
);
  task port.inc();
    int step;
    step = 2;
    port.n += step;
  endtask
endmodule

// Modport expression ports: 'b' renames 'a' although the interface also has a 'b',
// 'q' has no same-named interface item, 'r' names an item of a nested interface, 'e' names a
// struct, and 's' is qualified by the interface name
interface alias_sub_if;
  int x;
endinterface

interface alias_if;
  int a;
  int b;
  int c;
  int x;
  struct packed {int f;} d;
  alias_sub_if sub ();
  // Another modport's expressions do not apply to the provider's
  modport other(output .b(c), output .q(a));
  modport provider(output .b(a), output .q(c), output .r(sub.x), output .e(d),
                   output .s(alias_if.x), export task update(input int v),
                   export task set_bit(input int a, input int sub),
                   export function int get(input int alias_if));
  modport consumer(import task update(input int v),
                   import task set_bit(input int a, input int sub),
                   import function int get(input int alias_if));
endinterface

module alias_provider (
    alias_if.provider port
);
  task port.update(input int v);
    port.b = v;
    port.q = port.b + 1;
    port.r = v + 2;
    port.e.f = v + 3;
    port.s = v + 4;
  endtask

  // The arguments 'a' and 'sub' do not hide the interface's 'a' and 'sub'
  task port.set_bit(input int a, input int sub);
    port.b[a] = 1'b1;
    port.q[port.x - 9] = 1'b1;
    port.r[sub] = 1'b1;
  endtask

  // The argument 'alias_if' does not hide the interface
  function int port.get(input int alias_if);
    return port.b * 10 + port.q + alias_if;
  endfunction
endmodule

// Expression ports through which an export reads and writes, and an import reads, the items
// they name: 'a' and 'b' swap the interface's 'a' and 'b', 'ib' is an input port read by the
// body, 'w' names an item two interfaces down, 'r' names a queue
interface swap_leaf_if;
  logic [14:0] y;
endinterface

interface swap_sub_if;
  swap_leaf_if leaf ();
endinterface

interface swap_if;
  logic [14:0] a;
  logic [14:0] b;
  int q[$];
  swap_sub_if sub ();
  modport provider(output .a(b), output .b(a), input .ib(a), output .w(sub.leaf.y),
                   output .r(q), export task swap_set(input logic [14:0] v),
                   export function logic [14:0] swap_get());
  modport consumer(input .ra(a), input .rw(sub.leaf.y), import task swap_set(input logic [14:0] v),
                   import function logic [14:0] swap_get());
endinterface

module swap_provider (
    swap_if.provider port
);
  task port.swap_set(input logic [14:0] v);
    port.a = v;
    port.b = v ^ 15'h7fff;
    port.w = port.ib + 15'd3;
    port.r.push_back(int'(v));
    // Within a scope declaring a block named like the port, the block hides the port
    begin : outer
      begin : port
        logic [14:0] w;
        w = v;
      end
      port.w = port.w + 15'd1;
      `checkh(port.w, v + 15'd1);
    end
  endtask

  function logic [14:0] port.swap_get();
    return port.ib - port.a + 15'(port.r.size());
  endfunction
endmodule

// Calls the exports through an import modport, and reads its expression ports
module swap_consumer (
    swap_if.consumer port
);
  task automatic check(input logic [14:0] v);
    port.swap_set(v);
    `checkh(port.ra, v ^ 15'h7fff);
    `checkh(port.rw, (v ^ 15'h7fff) + 15'd3);
  endtask
endmodule

// An escaped identifier port spelled like a keyword
interface esc_if;
  int y;
  modport provider(output .x(y), export task esc_set(input int v));
  modport consumer(import task esc_set(input int v));
endinterface

module esc_provider (
    esc_if.provider \this
);
  task \this .esc_set(input int v);
    \this .x = v;
  endtask
endmodule

// A member of an object written through an input expression port
class box_c;
  int m;
endclass

interface box_if;
  box_c h;
  modport provider(input .h(h), export task box_set(input int v));
  modport consumer(import task box_set(input int v));
endinterface

module box_provider (
    box_if.provider port
);
  task port.box_set(input int v);
    port.h.m = v;
  endtask
endmodule

// An argument named like the port, or a package item imported by the body, hides it
typedef struct packed {int x;} arg_t;

package imp_pkg;
  arg_t port;
endpackage

interface arg_if;
  int y;
  modport provider(output .x(y), export function int arg_get(input arg_t port),
                   export task imp_set(input int v));
  modport consumer(import function int arg_get(input arg_t port), import task imp_set(input int v));
endinterface

module arg_provider (
    arg_if.provider port
);
  function int port.arg_get(input arg_t port);
    return port.x;
  endfunction

  task port.imp_set(input int v);
    import imp_pkg::port;
    port.x = v;
  endtask
endmodule

module t;
  bus_if bif ();
  driver drv (.port(bif.provider));
  counter cnt (.port(cif.provider));
  cnt_if cif ();
  alias_if aif0 ();
  alias_if aif1 ();
  alias_provider aprv0 (.port(aif0.provider));
  alias_provider aprv1 (.port(aif1.provider));
  swap_if sif[2] ();
  for (genvar g = 0; g < 2; ++g) begin : gen_swap
    swap_provider prv (.port(sif[g].provider));
    swap_consumer con (.port(sif[g].consumer));
  end

  esc_if eif ();
  arg_if aif ();
  box_if xif ();
  box_provider xprv (.port(xif.provider));
  arg_provider aprv (.port(aif.provider));
  esc_provider eprv (.\this (eif.provider));

  initial begin
    // Test: send -- multiple statements in task body
    bif.consumer.send(8'hAB);
    `checkh(bif.data, 8'hAB);
    `checkh(bif.result, 8'hAC);

    // Test: send again with different value
    bif.consumer.send(8'h42);
    `checkh(bif.data, 8'h42);
    `checkh(bif.result, 8'h43);

    // Test: accumulate -- multiple statements + two arguments
    bif.consumer.accumulate(8'h10, 8'h20);
    `checkh(bif.data, 8'h10);
    `checkh(bif.result, 8'h30);

    // Test 4: bodies with local variables, blocks and a with clause
    bif.consumer.add_items(3);
    `checkd(bif.sum, 7);
    `checkd(bif.consumer.doubled_sum(), 14);
    bif.clear();
    `checkd(bif.consumer.doubled_sum(), 0);
    cif.consumer.inc();
    `checkd(cif.n, 2);

    // Test: bodies write and read through modport expression ports
    aif0.consumer.update(5);
    aif1.consumer.update(7);
    `checkd(aif0.a, 5);
    `checkd(aif0.b, 0);
    `checkd(aif0.c, 6);
    `checkd(aif0.sub.x, 7);
    `checkd(aif0.d.f, 8);
    `checkd(aif0.x, 9);
    `checkd(aif1.a, 7);
    `checkd(aif1.b, 0);
    `checkd(aif1.c, 8);
    `checkd(aif1.sub.x, 9);
    `checkd(aif1.d.f, 10);
    `checkd(aif1.x, 11);
    `checkd(aif0.consumer.get(1000), 1056);
    `checkd(aif1.consumer.get(2000), 2078);
    aif0.consumer.set_bit(4, 3);
    `checkd(aif0.a, 21);
    `checkd(aif0.b, 0);
    `checkd(aif0.c, 7);
    `checkd(aif0.sub.x, 15);

    // Test: exports through swapped, nested and queue expression ports, per instance
    for (int i = 0; i < 5; ++i) begin
      logic [14:0] v;
      v = 15'(i * 4711 + 1);
      gen_swap[0].con.check(v);
      gen_swap[1].con.check(~v);
      `checkh(sif[0].b, v);
      `checkh(sif[0].a, v ^ 15'h7fff);
      `checkh(sif[0].sub.leaf.y, (v ^ 15'h7fff) + 15'd3);
      `checkh(sif[1].b, ~v);
      `checkh(sif[0].consumer.swap_get(), (v ^ 15'h7fff) - v + 15'(i + 1));
      `checkh(sif[1].consumer.swap_get(), (~v ^ 15'h7fff) - ~v + 15'(i + 1));
    end
    `checkd(sif[0].q.size(), 5);
    `checkd(sif[1].q[4], 32767 - (4 * 4711 + 1));

    // Test: an object member through an input expression port
    xif.h = new;
    xif.consumer.box_set(9);
    `checkd(xif.h.m, 9);

    // Test: an argument named like the port
    aif.y = 5;
    `checkd(aif.consumer.arg_get('{x: 77}), 77);
    aif.consumer.imp_set(78);
    `checkd(imp_pkg::port.x, 78);
    `checkd(aif.y, 5);

    // Test: an export through an escaped identifier port
    eif.consumer.esc_set(31);
    `checkd(eif.y, 31);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
