// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.5.12 example: the objects a list's rand handles reach are solved with its
// head, each once, with their own constraints and callbacks

class SList;
  rand int n;
  rand SList next;
  int pre_count;
  int post_count;
  constraint sort {if (next != null) n < next.n;}
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

// randc members of the objects of a list: each object's cycle its own (IEEE 1800-2023 18.4.2)
class RList;
  randc bit [1:0] r;
  rand int v;
  rand RList next;
  constraint sort {if (next != null) v < next.v;}
endclass

// An enum member of each object keeps to its enum's values
typedef enum bit [1:0] {
  RED = 2'd1,
  BLUE = 2'd2
} color_t;

class EList;
  rand color_t c;
  rand EList next;
  constraint alt {if (next != null) next.c != c;}
endclass

// Two handles holding the same object, which satisfies the constraints of both
class Twin;
  rand bit [15:0] v;
  rand Twin left;
  rand Twin right;
  constraint c {
    v < 1000;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

// Objects of distinct classes reached by a self-reaching object, each held by two handles of
// the one before
typedef class Step1;
typedef class Step2;
typedef class Step3;
typedef class Step4;
typedef class Step5;
typedef class Step6;
typedef class Step7;
typedef class Step8;
typedef class Step9;
typedef class Step10;
typedef class Step11;
typedef class Step12;

class Step12;
  rand bit [7:0] v;
  constraint c {v < 8'd200;}
endclass

class Step11;
  rand bit [7:0] v;
  rand Step12 left;
  rand Step12 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step10;
  rand bit [7:0] v;
  rand Step11 left;
  rand Step11 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step9;
  rand bit [7:0] v;
  rand Step10 left;
  rand Step10 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step8;
  rand bit [7:0] v;
  rand Step9 left;
  rand Step9 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step7;
  rand bit [7:0] v;
  rand Step8 left;
  rand Step8 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step6;
  rand bit [7:0] v;
  rand Step7 left;
  rand Step7 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step5;
  rand bit [7:0] v;
  rand Step6 left;
  rand Step6 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step4;
  rand bit [7:0] v;
  rand Step5 left;
  rand Step5 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step3;
  rand bit [7:0] v;
  rand Step4 left;
  rand Step4 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step2;
  rand bit [7:0] v;
  rand Step3 left;
  rand Step3 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Step1;
  rand bit [7:0] v;
  rand Step2 left;
  rand Step2 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Stepper;
  rand bit [7:0] v;
  rand Stepper next;
  rand Step1 branch;
  constraint c {
    if (next != null) v < next.v;
    if (branch != null) v < branch.v;
  }
endclass

// An object several handles of a merged family hold: its randc member advances once per call,
// so repeats no value within a permutation
class EndNode;
  rand bit [7:0] v;
  randc bit [1:0] r;
  constraint c {v < 8'd100;}
endclass

class InnerNode;
  rand bit [7:0] v;
  rand EndNode left;
  rand EndNode right;
  constraint c {
    v < left.v;
    v < right.v;
  }
endclass

class BranchNode;
  rand bit [7:0] v;
  rand InnerNode left;
  rand InnerNode right;
  constraint c {
    v < left.v;
    v < right.v;
  }
endclass

class Rooted;
  rand bit [7:0] v;
  rand Rooted next;
  rand BranchNode b;
  constraint c {
    if (next != null) v < next.v;
    if (b != null) v < b.v;
  }
endclass

// One object held by a handle a constraint reads, and by a handle or an element of an array of
// handles no constraint reads: its randc member advances once per call
class TwoRoute;
  rand bit [7:0] v;
  randc bit [1:0] r;
  rand TwoRoute selected;
  rand TwoRoute other;
  constraint c {if (selected != null) v < selected.v;}
endclass

class ArrRouteNode;
  rand bit [7:0] v;
  randc bit [1:0] r;
  rand ArrRouteNode next;
  constraint c {if (next != null) v < next.v;}
endclass

class ArrRoute;
  rand bit [7:0] v;
  rand ArrRouteNode selected;
  rand ArrRouteNode others[1];
  constraint c {if (selected != null) v < selected.v;}
endclass

// Calls of an object's randomize() by a callback of another object's call: each advances its
// randc member
class Trigger;
  rand ArrRouteNode inactive;
  ArrRouteNode child;
  bit [3:0] seen;
  int ok_count;
  function void pre_randomize();
    seen = 4'h0;
    ok_count = 0;
    repeat (4) begin
      ok_count += child.randomize();
      seen[child.r] = 1'b1;
    end
  endfunction
endclass

// Calls of a member object's randomize() by the holder's post_randomize(): each randomizes
// the object (IEEE 1800-2023 18.6.1)
class PostCaller;
  rand bit [7:0] free;
  rand bit [7:0] v;
  rand PostCaller nx;
  int distinct;
  constraint c {
    v < 8'd200;
    if (nx != null) v < nx.v;
  }
  function void post_randomize();
    bit seen[bit [7:0]];
    int ok;
    if (nx != null && nx.nx == null && distinct == 0) begin
      repeat (8) begin
        ok = nx.randomize();
        `checkd(ok, 1);
        seen[nx.free] = 1'b1;
      end
      distinct = seen.num();
    end
  endfunction
endclass

// Calls of a holder's randomize() by a callback of a member object of another call: each
// randomizes the holder's objects
class BridgeHolder;
  rand ArrRouteNode child;
  rand bit [7:0] v;
  constraint c {v < child.v;}
endclass

class Hook;
  BridgeHolder bridge;
  int ok_count;
  bit [3:0] seen;
  function void pre_randomize();
    seen = 4'h0;
    ok_count = 0;
    repeat (4) begin
      ok_count += bridge.randomize();
      seen[bridge.child.r] = 1'b1;
    end
  endfunction
endclass

class HookTop;
  rand Hook hook;
endclass

// One object held by a handle a constraint reads, and through an element of an array of
// handles of a class of a cycle of handles: its randc member advances once per call
typedef class BridgeOf;

class BridgeBack;
  rand BridgeOf bridge;
endclass

class BridgeOf;
  rand BridgeBack peer;
  rand ArrRouteNode others[1];
endclass

class BridgeOuter;
  rand bit [7:0] v;
  rand ArrRouteNode selected;
  rand BridgeOf bridges[1];
  constraint c {if (selected != null) v < selected.v;}
endclass

// The same through an element of an array of handles of an interface class the object's class
// implements beside extending its base class
interface class IfaceOf;
  pure virtual function int marker();
endclass

class IfaceBase;
  rand bit [7:0] v;
endclass

class IfaceNode extends IfaceBase implements IfaceOf;
  randc bit [1:0] r;
  rand IfaceNode next;
  constraint c {if (next != null) v < next.v;}
  virtual function int marker();
    return 1;
  endfunction
endclass

typedef class IfaceBridge;

class IfaceBack;
  rand IfaceBridge bridge;
endclass

class IfaceBridge;
  rand IfaceBack peer;
  rand IfaceOf others[1];
endclass

class IfaceOuter;
  rand bit [7:0] v;
  rand IfaceNode selected;
  rand IfaceBridge bridges[1];
  constraint c {if (selected != null) v < selected.v;}
endclass

// The same object held by a handle of its class and by an element of an array of handles of an
// interface class it implements: its callbacks run once per call
class IfaceCbNode extends IfaceBase implements IfaceOf;
  rand IfaceCbNode next;
  int pre;
  int post;
  constraint c {if (next != null) v < next.v;}
  virtual function int marker();
    return 2;
  endfunction
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class IfaceCbHolder;
  rand bit [7:0] v;
  rand IfaceCbNode selected;
  rand IfaceOf other[1];
  constraint c {if (selected != null) v < selected.v;}
endclass

// A self-reaching object reading through its null handle, merged into a holder through an
// object of a derived class, fails the call (IEEE 1800-2023 18.5.12)
class Chain;
  rand int value;
  rand Chain next;
  constraint c {next.value > value;}
endclass

class Mid;
  rand Chain n;
  rand int x;
  constraint c {n.value > x;}
endclass

class MidD extends Mid;
  constraint d {x > 0;}
endclass

class Top;
  rand Mid m;
  constraint c {m.x > 10;}
endclass

// A handle of a base class holding objects of a derived class adding a constraint
class Base;
  rand int v;
  rand Base next;
  constraint c {if (next != null) v < next.v;}
endclass

class Derived extends Base;
  rand bit [6:0] extra;
  constraint cd {extra == 7'd17;}
endclass

// A member object no constraint reads, beside one a constraint reads, whose callbacks run only
// once the call succeeded
class Leaf;
  rand bit [6:0] v;
endclass

class Holder;
  rand bit [6:0] v;
  rand Holder next;
  rand Leaf leaf;
  bit fail;
  int pre_count;
  int post_count;
  constraint c {
    if (leaf != null) leaf.v == v;
    if (fail) {
      v == 1;
      v == 2;
    }
  }
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

// A cycle of two classes, constraining across it
typedef class Pong;
class Ping;
  rand bit [3:0] x;
  rand Pong pong;
  constraint c {if (pong != null) x < pong.y;}
endclass

class Pong;
  rand bit [3:0] y;
  rand Ping ping;
  constraint c {y > 4'd8;}
endclass

module t;
  function automatic SList newList(int len);
    SList head = null;
    repeat (len) begin
      automatic SList node = new;
      node.next = head;
      head = node;
    end
    return head;
  endfunction

  function automatic bit sorted(SList head);
    for (SList node = head; node != null && node.next != null; node = node.next) begin
      if (!(node.n < node.next.n)) return 0;
    end
    return 1;
  endfunction

  initial begin
    SList head;
    int res;
    // Lists of 1, 3 and 6 objects
    for (int len = 1; len <= 6; len += (len == 1) ? 2 : 3) begin
      head = newList(len);
      repeat (20) begin
        res = head.randomize();
        `checkd(res, 1);
        `checkd(sorted(head), 1'b1);
      end
      // Each object's callbacks once per call
      for (SList node = head; node != null; node = node.next) begin
        `checkd(node.pre_count, 20);
        `checkd(node.post_count, 20);
      end
    end

    // A cycle back to the head: n < n is unsatisfiable, so the values are kept (18.6.3)
    head = newList(3);
    head.next.next.next = head;
    head.n = 5;
    res = head.randomize();
    `checkd(res, 0);
    `checkd(head.n, 5);
    head.next.next.next = null;

    // A member's rand_mode off keeps its value, still constraining the others
    head = newList(4);
    head.next.next.n = 100;
    head.next.next.n.rand_mode(0);
    repeat (10) begin
      res = head.randomize();
      `checkd(res, 1);
      `checkd(sorted(head), 1'b1);
      `checkd(head.next.next.n, 100);
    end

    // One object's constraint off
    head = newList(4);
    head.next.sort.constraint_mode(0);
    repeat (10) begin
      res = head.randomize();
      `checkd(res, 1);
      `checkd(head.n < head.next.n, 1'b1);
      `checkd(head.next.next.n < head.next.next.next.n, 1'b1);
    end

    // A cycle of two classes
    begin
      automatic Ping ping = new;
      automatic Pong pong = new;
      ping.pong = pong;
      pong.ping = ping;
      repeat (10) begin
        res = ping.randomize();
        `checkd(res, 1);
        `checkd(ping.x < pong.y, 1'b1);
        `checkd(pong.y > 4'd8, 1'b1);
      end
      // Free the objects holding each other
      pong.ping = null;
    end

    // Each object's randc member repeats no value within a permutation, which restarts only
    // once all its values were taken, as nothing constrains it
    begin
      automatic RList nodes[3];
      bit [3:0] seen[3];
      foreach (nodes[i]) nodes[i] = new;
      nodes[0].next = nodes[1];
      nodes[1].next = nodes[2];
      seen = '{default: 4'h0};
      repeat (40) begin
        res = nodes[0].randomize();
        `checkd(res, 1);
        foreach (nodes[i]) begin
          if (seen[i][nodes[i].r]) begin
            `checkd(seen[i], 4'hf);
            seen[i] = 4'h0;
          end
          seen[i][nodes[i].r] = 1'b1;
        end
      end
    end

    begin
      automatic EList e = new;
      e.next = new;
      e.next.next = new;
      repeat (30) begin
        res = e.randomize();
        `checkd(res, 1);
        for (EList node = e; node != null; node = node.next) begin
          `checkd(node.c == RED || node.c == BLUE, 1'b1);
          if (node.next != null) `checkd(node.c != node.next.c, 1'b1);
        end
      end
    end

    // A chain of 33 objects, each but the first held by two handles of the one before
    begin
      automatic Twin root = new;
      automatic Twin tail = root;
      repeat (32) begin
        tail.left = new;
        tail.right = tail.left;
        tail = tail.left;
      end
      res = root.randomize();
      `checkd(res, 1);
      for (Twin node = root; node.left != null; node = node.left) begin
        `checkd(node.v < node.left.v, 1'b1);
      end
    end

    begin
      automatic Stepper root = new;
      root.next = new;
      root.next.branch = new;
      begin
        automatic Step1 s1 = root.next.branch;
        s1.left = new;
        s1.right = s1.left;
        s1.left.left = new;
        s1.left.right = s1.left.left;
        s1.left.left.left = new;
        s1.left.left.right = s1.left.left.left;
        s1.left.left.left.left = new;
        s1.left.left.left.right = s1.left.left.left.left;
        s1.left.left.left.left.left = new;
        s1.left.left.left.left.right = s1.left.left.left.left.left;
        s1.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.right = s1.left.left.left.left.left.left;
        s1.left.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.left.right = s1.left.left.left.left.left.left.left;
        s1.left.left.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.left.left.right = s1.left.left.left.left.left.left.left.left;
        s1.left.left.left.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.left.left.left.right
            = s1.left.left.left.left.left.left.left.left.left;
        s1.left.left.left.left.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.left.left.left.left.right
            = s1.left.left.left.left.left.left.left.left.left.left;
        s1.left.left.left.left.left.left.left.left.left.left.left = new;
        s1.left.left.left.left.left.left.left.left.left.left.right
            = s1.left.left.left.left.left.left.left.left.left.left.left;
      end
      res = root.randomize();
      `checkd(res, 1);
      `checkd(root.v < root.next.v, 1'b1);
      `checkd(root.next.v < root.next.branch.v, 1'b1);
      `checkd(root.next.branch.v < root.next.branch.left.v, 1'b1);
    end

    begin
      automatic Top top = new;
      automatic MidD mid = new;
      top.m = mid;
      mid.n = new;
      mid.x = 17;
      mid.n.value = 123;
      res = top.randomize();
      `checkd(res, 0);
      `checkd(mid.x, 17);
      `checkd(mid.n.value, 123);
      mid.n.next = new;
      res = top.randomize();
      `checkd(res, 0);
      mid.n.next = null;
    end

    begin
      automatic Rooted root = new;
      automatic InnerNode mid = new;
      automatic EndNode leaf = new;
      bit [3:0] seen;
      root.next = new;
      root.next.b = new;
      root.next.b.left = mid;
      root.next.b.right = mid;
      mid.left = leaf;
      mid.right = leaf;
      seen = 4'h0;
      repeat (40) begin
        res = root.randomize();
        `checkd(res, 1);
        if (seen[leaf.r]) begin
          `checkd(seen, 4'hf);
          seen = 4'h0;
        end
        seen[leaf.r] = 1'b1;
      end
    end

    begin
      automatic TwoRoute root = new;
      automatic TwoRoute leaf = new;
      bit [3:0] seen;
      root.selected = leaf;
      root.other = leaf;
      seen = 4'h0;
      repeat (40) begin
        res = root.randomize();
        `checkd(res, 1);
        `checkd(root.v < leaf.v, 1'b1);
        if (seen[leaf.r]) begin
          `checkd(seen, 4'hf);
          seen = 4'h0;
        end
        seen[leaf.r] = 1'b1;
      end
    end
    begin
      automatic ArrRoute root = new;
      automatic ArrRouteNode leaf = new;
      bit [3:0] seen;
      root.selected = leaf;
      root.others[0] = leaf;
      seen = 4'h0;
      repeat (40) begin
        res = root.randomize();
        `checkd(res, 1);
        `checkd(root.v < leaf.v, 1'b1);
        if (seen[leaf.r]) begin
          `checkd(seen, 4'hf);
          seen = 4'h0;
        end
        seen[leaf.r] = 1'b1;
      end
    end

    begin
      automatic Trigger trigger = new;
      trigger.child = new;
      res = trigger.randomize();
      `checkd(res, 1);
      `checkd(trigger.ok_count, 4);
      `checkd(trigger.seen, 4'hf);
    end

    begin
      automatic PostCaller pc = new;
      pc.nx = new;
      res = pc.randomize();
      `checkd(res, 1);
      `checkd(pc.distinct > 4, 1'b1);
    end

    begin
      automatic HookTop top = new;
      top.hook = new;
      top.hook.bridge = new;
      top.hook.bridge.child = new;
      res = top.randomize();
      `checkd(res, 1);
      `checkd(top.hook.ok_count, 4);
      `checkd(top.hook.seen, 4'hf);
    end

    for (int paths = 1; paths <= 2; ++paths) begin
      automatic BridgeOuter root = new;
      automatic ArrRouteNode leaf = new;
      bit [3:0] seen;
      root.selected = leaf;
      root.bridges[0] = new;
      if (paths == 2) root.bridges[0].others[0] = leaf;
      seen = 4'h0;
      repeat (40) begin
        res = root.randomize();
        `checkd(res, 1);
        `checkd(root.v < leaf.v, 1'b1);
        if (seen[leaf.r]) begin
          `checkd(seen, 4'hf);
          seen = 4'h0;
        end
        seen[leaf.r] = 1'b1;
      end
    end

    for (int paths = 1; paths <= 2; ++paths) begin
      automatic IfaceOuter root = new;
      automatic IfaceNode leaf = new;
      bit [3:0] seen;
      root.selected = leaf;
      root.bridges[0] = new;
      if (paths == 2) root.bridges[0].others[0] = leaf;
      seen = 4'h0;
      repeat (40) begin
        res = root.randomize();
        `checkd(res, 1);
        `checkd(root.v < leaf.v, 1'b1);
        if (seen[leaf.r]) begin
          `checkd(seen, 4'hf);
          seen = 4'h0;
        end
        seen[leaf.r] = 1'b1;
      end
    end

    for (int paths = 1; paths <= 2; ++paths) begin
      automatic IfaceCbHolder h = new;
      automatic IfaceCbNode leaf = new;
      h.selected = leaf;
      if (paths == 2) h.other[0] = leaf;
      repeat (3) begin
        res = h.randomize();
        `checkd(res, 1);
      end
      `checkd(leaf.pre, 3);
      `checkd(leaf.post, 3);
    end

    // A list of 256 objects of the derived class, held by handles of the base class
    begin
      automatic Derived first = new;
      automatic Base tail = first;
      repeat (255) begin
        automatic Derived node = new;
        tail.next = node;
        tail = node;
      end
      res = first.randomize();
      `checkd(res, 1);
      for (Base node = first; node.next != null; node = node.next) begin
        `checkd(node.v < node.next.v, 1'b1);
      end
      `checkd(first.extra, 7'd17);
    end

    // A failing call: the member object's pre_randomize() ran, its post_randomize() did not,
    // and its value is kept
    begin
      automatic Holder h = new;
      h.next = new;
      h.leaf = new;
      h.next.v = 7'd123;
      h.fail = 1'b1;
      res = h.randomize();
      `checkd(res, 0);
      `checkd(h.next.pre_count, 1);
      `checkd(h.next.post_count, 0);
      `checkd(h.next.v, 7'd123);
      h.fail = 1'b0;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.next.post_count, 1);
    end

    // A long list
    head = newList(256);
    res = head.randomize();
    `checkd(res, 1);
    `checkd(sorted(head), 1'b1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
