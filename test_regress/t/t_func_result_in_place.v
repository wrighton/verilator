// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The variable a call's result is assigned to keeps its value until the call and the copies to its
// output and inout arguments are done
module t;

  typedef logic [3:0][7:0] bytes_t;
  typedef enum {
    IDLE,
    BUSY,
    DONE
  } state_t;
  typedef struct {
    int id;
    int count;
  } pair_t;

  function automatic int add(inout logic [7:0] value);
    value += 8'h50;
    return 3;
  endfunction
  function automatic int give(output logic [7:0] value);
    value = 8'h52;
    return 3;
  endfunction
  function automatic int giveIndex(output logic [7:0] value, output int index);
    value = 8'h52;
    index = 0;
    return 3;
  endfunction

  function automatic logic [7:0] replaceBy(inout logic [7:0] value, input logic [7:0] result);
    value = 8'h07;
    return result;
  endfunction
  function automatic pair_t makePair(output int id);
    id = 9;
    makePair.id = 5;
    makePair.count = 6;
  endfunction

  class Item;
    Item nextp;
    int id;
    function new(int i);
      id = i;
    endfunction
  endclass

  function automatic Item detach(inout Item itemp);
    detach = itemp;
    itemp = null;
  endfunction

  typedef struct {
    int count;
    Item itemp;
  } holder_t;
  typedef Item items_t[2];
  class Pool;
    Item items[$];
  endclass
  Item pool[2];
  Pool poolp = new;
  int ids[4] = '{0, 7, 1, 9};

  // Functions that set no result, or argument, for an unknown id
  function automatic Item find(int id);
    foreach (pool[i]) if (pool[i].id == id) return pool[i];
  endfunction
  function automatic Item findNoInline(int id, Item itemp);
    // verilator no_inline_task
    if (itemp.id == id) return itemp;
  endfunction
  function automatic Item findBoth(int id, inout Item itemp);
    foreach (pool[i]) begin
      if (pool[i].id == id) begin
        itemp = pool[i];
        findBoth = pool[i];
      end
    end
  endfunction
  function automatic Item findPool(int id, Pool fromp, inout Item itemp);
    foreach (fromp.items[i]) begin
      if (fromp.items[i].id == id) begin
        itemp = fromp.items[i];
        findPool = fromp.items[i];
      end
    end
  endfunction
  function automatic holder_t findHolder(int id);
    foreach (pool[i]) if (pool[i].id == id) findHolder.itemp = pool[i];
  endfunction
  function automatic items_t findItems(int id);
    foreach (pool[i]) if (pool[i].id == id) findItems[1] = pool[i];
  endfunction
  function static int lastFound(int id);
    foreach (pool[i]) if (pool[i].id == id) return id;
  endfunction

  // Read their result. The first never sets it, so that is always the default value
  function static int plusUnset(inout int value);
    value ^= 3;
    return plusUnset + value;
  endfunction
  function static int plusLast(inout int value);
    value ^= 3;
    plusLast = plusLast + value;
  endfunction
  function static int countCalls(output int value);
    value = 9;
    countCalls = countCalls + 1;
  endfunction
  // Also gives the id, and changes the argument for any
  function static int lastCounted(int id, inout logic [7:0] value);
    value += 8'h10;
    if (id < 2) lastCounted = id + 1;
  endfunction

  typedef int que_t[$];
  typedef int dyn_t[];

  class Base;
    int x;
    virtual function int overridden();
      return 0;
    endfunction
  endclass

  class Checker extends Base;
    // Methods reading the member that gets their result
    state_t state;
    function state_t nextState();
      nextState = IDLE;
      case (state)
        IDLE: nextState = BUSY;
        BUSY: nextState = DONE;
        default: ;
      endcase
    endfunction
    function int early();
      if (x == 9) return 3;
      return x + 4;
    endfunction
    function int keepOne();
      if (x == 1) keepOne = 5;
    endfunction
    function int sum();
      sum = 0;
      for (int i = 0; i < x; ++i) sum += 2;
    endfunction
    function int getX();
      return x;
    endfunction
    function int deeper();
      deeper = 5;
      if (getX() == 5) deeper = 6;
    endfunction
    virtual function int overridden();
      overridden = 5;
      if (x == 5) overridden = 6;
    endfunction
    que_t que;
    function que_t grow();
      grow.push_back(7);
      foreach (que[i]) grow.push_back(que[i]);
    endfunction
    function que_t firstIds(int count);
      for (int i = 0; i < count; ++i) firstIds.push_back(i);
    endfunction
    dyn_t dyn;
    function dyn_t newIds(int count);
      if (count > 0) newIds = new[count];
      foreach (newIds[i]) newIds[i] = i + 1;
    endfunction
    function Item thisDeep(int depth);
      thisDeep = pool[0];
      if (depth > 0) foundp = thisDeep(depth - 1);
    endfunction
    string name;
    function string nextName();
      nextName = "a";
      if (name == "a") nextName = "b";
    endfunction
    function void keepOneByRef(ref int value);
      value = keepOne();
    endfunction
    static function int readOther(Checker otherp);
      readOther = 5;
      if (otherp.x == 5) readOther = 6;
    endfunction

    Checker selfp;
    function void checkMembers();
      bytes_t value;
      state = IDLE;
      state = nextState();
      `checkd(state, BUSY);
      state = nextState();
      `checkd(state, DONE);
      state = nextState();
      `checkd(state, IDLE);
      x = 1;
      x = early();
      `checkd(x, 5);
      x = 9;
      x = early();
      `checkd(x, 3);
      x = 1;
      x = keepOne();
      `checkd(x, 5);
      x = 1;
      x = 0 + keepOne();
      `checkd(x, 5);
      x = 4;
      x = sum();
      `checkd(x, 8);
      x = 1;
      x = deeper();
      `checkd(x, 5);
      x = 1;
      x = overridden();
      `checkd(x, 5);
      que = '{1, 2};
      que = grow();
      `checkd(que.size(), 3);
      `checkd(que[0], 7);
      `checkd(que[2], 2);
      x = 1;
      x = readOther(this);
      `checkd(x, 5);
      x = 1;
      keepOneByRef(x);
      `checkd(x, 5);
      name = "z";
      name = nextName();
      `checks(name, "a");
      name = nextName();
      `checks(name, "b");
      // Members in the index of an argument, also of another handle to the object
      selfp = this;
      value = 32'h04030201;
      x = 1;
      x = add(value[x]);
      `checkh(value, 32'h04035201);
      `checkd(x, 3);
      value = 32'h04030201;
      x = 1;
      x = add(value[selfp.x]);
      `checkh(value, 32'h04035201);
      `checkd(x, 3);
      selfp = null;
    endfunction

    // Without a result, that of an automatic function is not the one of an earlier call
    Item foundp;
    holder_t holder;
    items_t items;
    function void checkNoResult();
      Item itemp;
      foreach (ids[i]) begin
        foundp = null;
        foundp = find(ids[i]);
        `checkd(foundp != null, ids[i] < 2);
        foundp = null;
        foundp = findNoInline(ids[i], pool[0]);
        `checkd(foundp != null, ids[i] == 0);
        holder.itemp = null;
        holder = findHolder(ids[i]);
        `checkd(holder.itemp != null, ids[i] < 2);
        items[1] = null;
        items = findItems(ids[i]);
        `checkd(items[1] != null, ids[i] < 2);
        itemp = null;
        itemp = findBoth(ids[i], itemp);
        `checkd(itemp != null, ids[i] < 2);
        // Nor are elements of an earlier call left
        que = firstIds(2 * i);
        `checkd(que.size(), 2 * i);
        if (i > 0) `checkd(que[2*i-1], 2 * i - 1);
        dyn = newIds(i);
        `checkd(dyn.size(), i);
        if (i > 0) `checkd(dyn[i-1], i);
      end
      // Each call of a recursive method has its own result
      foundp = null;
      itemp = thisDeep(2);
      `checkd(itemp == pool[0], 1);
      `checkd(foundp == pool[0], 1);
    endfunction
    // While a static function keeps its last result
    function void checkStatic(int id, int expected);
      x = lastFound(id);
      `checkd(x, expected);
    endfunction
    function void checkStaticArgument();
      bytes_t value;
      int i;
      value = 32'h04030201;
      i = 1;
      i = lastCounted(1, value[i]);
      `checkh(value, 32'h04031201);
      `checkd(i, 2);
      i = lastCounted(7, value[i]);
      `checkh(value, 32'h04131201);
      `checkd(i, 2);
      // The function doesn't read the variable that gets the result
      i = 5;
      i = plusUnset(i);
      `checkd(i, 6);
      for (int pass = 0; pass < 3; ++pass) begin
        i = 5;
        i = plusUnset(i);
        `checkd(i, 6);
        x = 5;
        x = plusUnset(x);
        `checkd(x, 6);
      end
      i = 5;
      i = plusLast(i);
      `checkd(i, 6);
      i = plusLast(i);
      `checkd(i, 11);
      for (int pass = 1; pass < 4; ++pass) begin
        i = 5;
        i = countCalls(i);
        `checkd(i, pass);
      end
    endfunction

    function void checkLocals();
      begin
        bytes_t value;
        int i;
        value = 32'h04030201;
        i = 1;
        i = add(value[i]);
        `checkh(value, 32'h04035201);
        `checkd(i, 3);
        value = 32'h04030201;
        i = 1;
        i = give(value[i]);
        `checkh(value, 32'h04035201);
        `checkd(i, 3);
        // Also given to another argument
        value = 32'h04030201;
        i = 1;
        i = giveIndex(value[i], i);
        `checkh(value, 32'h04035201);
        `checkd(i, 3);
      end
      begin
        // A member of the variable itself
        pair_t pair;
        pair = makePair(pair.id);
        `checkd(pair.id, 5);
        `checkd(pair.count, 6);
      end
      begin
        // The result is outside of the array
        logic [7:0] arr[3];
        int i;
        arr = '{1, 2, 3};
        i = 1;
        i = add(arr[i&3]);
        `checkh(arr[0], 8'h01);
        `checkh(arr[1], 8'h52);
        `checkh(arr[2], 8'h03);
        `checkd(i, 3);
      end
      begin
        logic [7:0] bytes[$];
        int i;
        bytes = '{1, 2, 3, 4};
        i = 1;
        i = give(bytes[i]);
        `checkh(bytes[1], 8'h52);
        `checkh(bytes[3], 8'h04);
        `checkd(i, 3);
      end
      begin
        // Through the handle
        Item firstp;
        Item itemp;
        firstp = new(1);
        firstp.nextp = new(2);
        firstp.nextp.nextp = new(3);
        itemp = firstp;
        itemp = detach(itemp.nextp);
        `checkd(itemp.id, 2);
        `checkd(firstp.nextp == null, 1);
        `checkd(itemp.nextp.id, 3);
      end
    endfunction
  endclass

  // Locals of a task
  task automatic checkTask();
    logic [7:0] arr[4];
    logic [7:0] value;
    int i;
    arr = '{1, 2, 3, 4};
    i = 1;
    i = add(arr[i]);
    `checkh(arr[1], 8'h52);
    `checkh(arr[3], 8'h04);
    `checkd(i, 3);
    // Also given to the argument itself
    value = 8'h05;
    value = replaceBy(value, 8'h0d);
    `checkh(value, 8'h0d);
  endtask

  // Also for a variable of a loop, declared again in each pass
  initial begin
    for (int i = 0; i < 2; ++i) begin
      automatic Item itemp = new(i);
      poolp.items.push_back(itemp);
    end
    foreach (ids[i]) begin
      automatic Item itemp;
      itemp = null;
      itemp = findPool(ids[i], poolp, itemp);
      `checkd(itemp != null, ids[i] < 2);
    end
  end

  Checker checkerp;

  initial begin
    checkerp = new;
    checkerp.checkMembers();
    checkerp.checkLocals();
    pool[0] = new(0);
    pool[1] = new(1);
    checkerp.checkNoResult();
    checkerp.checkStatic(1, 1);
    checkerp.checkStatic(7, 1);
    checkerp.checkStatic(9, 1);
    checkerp.checkStaticArgument();
    checkTask();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
