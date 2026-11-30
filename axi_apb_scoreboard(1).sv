`ifndef GUARD_X2P_UVM_SCOREBOARD
`define GUARD_X2P_UVM_SCOREBOARD

`uvm_analysis_imp_decl(_axi)

class axi_apb_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(axi_apb_scoreboard)

  localparam int PORTS = 32;
  typedef struct packed {
    logic [63:0] data;
    logic [7:0] strb;
    logic last;
  } write_beat_t;

  uvm_analysis_imp_axi #(svt_axi_transaction, axi_apb_scoreboard) axi_export;
  uvm_tlm_analysis_fifo #(svt_apb_transaction) apb_fifo[PORTS];
  svt_axi_vif axi_vif;
  virtual svt_apb_if apb_vif;

  bit [31:0] slave_base[PORTS];
  int unsigned window_bytes[PORTS];
  bit slave_enabled[PORTS], mask_enabled[PORTS];
  bit check_memory_readback = 1;
  bit skip_zero_strobe_words = 0;
  int unsigned min_axi_transactions = 1;
  svt_axi_transaction::resp_type_enum decode_resp = svt_axi_transaction::SLVERR;

  protected bit active, writing, response_seen;
  protected logic [7:0] request_id;
  protected bit [31:0] request_addr;
  protected logic [1:0] burst;
  protected int port_index;
  protected int unsigned beats, beat_bytes, apb_word_index, read_index;
  protected bit write_error;
  protected write_beat_t write_beats[$];
  protected logic [31:0] read_words[$];
  protected logic read_errors[$];
  protected logic [7:0] model_mem[bit [31:0]];

  protected bit setup_seen, setup_matches;
  protected logic [31:0] setup_sel, setup_addr, setup_data;
  protected logic [3:0] setup_strb;
  protected logic setup_write;
  protected int unsigned wait_cycles;
  protected bit address_printed;
  protected string log_rows[$];
  protected realtime request_start_ns;
  localparam string BORDER = "+----------------+-------+------+------------+----------+------------+------------+--------+";
  protected bit [31:0] last_log_addr;
  int unsigned mismatch_count, axi_completed, vip_axi_completed, checked_apb_count;

  function new(string name = "axi_apb_scoreboard", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    axi_export = new("axi_export", this);
    foreach (apb_fifo[i])
      apb_fifo[i] = new($sformatf("apb_fifo_%0d", i), this);
    if (!uvm_config_db#(svt_axi_vif)::get(this, "", "scb_axi_vif", axi_vif) ||
        axi_vif == null)
      `uvm_fatal("SCB_AXI_VIF", "Missing scb_axi_vif")
    if (!uvm_config_db#(virtual svt_apb_if)::get(this, "", "scb_apb_vif", apb_vif) ||
        apb_vif == null)
      `uvm_fatal("SCB_APB_VIF", "Missing scb_apb_vif")
    foreach (slave_base[i]) begin
      slave_base[i] = i < 27 ? 32'hA400_0000 + i * 32'h0010_0000
                            : 32'h99B0_0000 + (i-27) * 32'h0010_0000;
      window_bytes[i] = 1024;
      slave_enabled[i] = 1;
      mask_enabled[i] = 1;
    end
  endfunction

  function void set_slave_window(int unsigned port, bit [31:0] base_addr,
                                 bit enabled = 1);
    if (port >= PORTS)
      `uvm_fatal("SCB_CFG", "Invalid APB slave index")
    slave_base[port] = base_addr;
    slave_enabled[port] = enabled;
  endfunction

  function void set_window_bytes(int unsigned port, int unsigned bytes);
    if (port >= PORTS || !(bytes inside {1024, 2048, 4096, 8192, 16384, 32768, 65536, 131072, 262144}))
      `uvm_fatal("SCB_CFG", "Invalid APB slave index or window size")
    window_bytes[port] = bytes;
  endfunction

  function void set_addr_mask(int unsigned port, bit enabled);
    if (port >= PORTS)
      `uvm_fatal("SCB_CFG", "Invalid APB slave index")
    mask_enabled[port] = enabled;
  endfunction

  function void set_decode_response(svt_axi_transaction::resp_type_enum response);
    decode_resp = response;
  endfunction

  function void set_zero_strobe_policy(bit skip_transfer);
    skip_zero_strobe_words = skip_transfer;
  endfunction

  protected function void fail(string tag, string message);
    mismatch_count++;
    `uvm_error(tag, message)
  endfunction

  protected function void check_row(string tag, string name, bit [31:0] addr,
                                    int beat, string expected, string actual,
                                    bit passed);
    string addr_text, beat_text, row;
    addr_text = {10{" "}};
    if (!address_printed || addr != last_log_addr) begin
      addr_text = $sformatf("0x%08h", addr);
      last_log_addr = addr;
      address_printed = 1;
    end
    beat_text = beat < 0 ? "-" : $sformatf("%0d", beat);
    row = $sformatf("| %14.3f | %-5s | %4s | %-10s | %-8s | %-10s | %-10s | %-6s |",
                    $realtime / 1ns, writing ? "WRITE" : "READ",
                    beat_text, addr_text, name,
                    expected, actual, passed ? "PASS" : "*FAIL*");
    log_rows.push_back(row);
    if (!passed)
      fail(tag, row);
  endfunction

  protected function void print_transaction(string state);
    string block;
    if (!active) return;
    block = $sformatf("[SCB_TXN] %s id=0x%02h beats=%0d bytes/beat=%0d start=%0.3f ns addr=0x%08h %s",
                      writing ? "WRITE" : "READ", request_id, beats, beat_bytes,
                      request_start_ns, request_addr, state);
    block = {block, "\n", BORDER,
             "\n|      Time (ns) | Dir   | Beat | AXI addr   | Check    | Expected   | Actual     | Status |",
             "\n", BORDER};
    foreach (log_rows[i]) block = {block, "\n", log_rows[i]};
    $display("%s", {block, "\n", BORDER});
    log_rows.delete();
  endfunction

  virtual function void pre_abort();
    print_transaction("ABORTED");
    super.pre_abort();
  endfunction

  protected function void clear_request();
    active = 0;
    response_seen = 0;
    write_error = 0;
    apb_word_index = 0;
    read_index = 0;
    write_beats.delete();
    read_words.delete();
    read_errors.delete();
  endfunction

  function void handle_reset(string reason = "reset", bit clear_memory = 1);
    print_transaction("RESET");
    clear_request();
    setup_seen = 0;
    wait_cycles = 0;
    foreach (apb_fifo[i])
      apb_fifo[i].flush();
    if (clear_memory)
      model_mem.delete();
    `uvm_info("SCB_RESET", reason, UVM_LOW)
  endfunction

  virtual function void write_axi(svt_axi_transaction tr);
    if (tr == null)
      fail("SCB_AXI_VIP", "AXI VIP published null");
    else
      vip_axi_completed++;
  endfunction

  protected function int decode_port(bit [31:0] addr);
    foreach (slave_base[i])
      if (slave_enabled[i] && addr >= slave_base[i] &&
          (addr-slave_base[i]) < window_bytes[i])
        return i;
    return -1;
  endfunction

  protected function int unsigned words_per_beat();
    return beat_bytes == 8 ? 2 : 1;
  endfunction

  protected function bit [31:0] beat_addr(int unsigned b);
    int unsigned span;
    bit [31:0] base_addr;
    case (burst)
      2'b00: return request_addr;
      2'b01: return request_addr + b * beat_bytes;
      default: begin
        span = beats * beat_bytes;
        base_addr = request_addr & ~(span-1);
        return base_addr + ((request_addr-base_addr + b*beat_bytes) % span);
      end
    endcase
  endfunction

  protected function bit [31:0] word_addr(int unsigned index);
    return (beat_addr(index / words_per_beat()) & 32'hFFFF_FFFC) +
           4 * (index % words_per_beat());
  endfunction

  protected function void skip_empty_words();
    int unsigned beat, lane;
    if (!active || !writing || !skip_zero_strobe_words)
      return;
    while (apb_word_index < beats*words_per_beat()) begin
      beat = apb_word_index / words_per_beat();
      if (beat >= write_beats.size())
        return;
      lane = word_addr(apb_word_index) & 7;
      if (write_beats[beat].strb[lane +: 4] !== 4'b0000)
        return;
      apb_word_index++;
    end
  endfunction

  protected function void start_request(bit wr, logic [7:0] id,
                                        logic [31:0] addr, logic [7:0] len,
                                        logic [2:0] size, logic [1:0] kind);
    if (active)
      `uvm_fatal("SCB_SCOPE", "Only one outstanding AXI request is supported")
    if ($isunknown({id, addr, len, size, kind}) || size > 3 || kind == 2'b11)
      `uvm_fatal("SCB_AXI_REQUEST", "Invalid AXI address or control")
    beat_bytes = 1 << size;
    if (addr % beat_bytes != 0)
      `uvm_fatal("SCB_SCOPE", "Only aligned AXI accesses are supported")
    beats = int'(len) + 1;
    if (kind == 2'b10 && !(beats inside {2, 4, 8, 16}))
      `uvm_fatal("SCB_AXI_REQUEST", "Invalid WRAP burst length")
    request_id = id;
    request_addr = addr;
    port_index = decode_port(addr);
    burst = kind;
    writing = wr;
    active = 1;
    request_start_ns = $realtime / 1ns;
    address_printed = 0;
    `uvm_info(wr ? "SCB_AW" : "SCB_AR",
      $sformatf("addr=%08h id=%08b beats=%0d bytes=%0d expected_port=%0d",
                addr, id, beats, beat_bytes, port_index), UVM_HIGH)
  endfunction

  protected function void check_response(bit wr, logic [7:0] id,
                                         logic [1:0] resp, logic last,
                                         logic [63:0] data);
    logic [1:0] expected_resp;
    logic [7:0] expected_byte, actual_byte;
    bit beat_error;
    bit [31:0] addr;
    int beat, first_word, lane;
    beat = wr ? -1 : int'(read_index);
    addr = wr ? request_addr : beat_addr(read_index);

    check_row(wr ? "SCB_BID_MISMATCH" : "SCB_RID_MISMATCH",
              wr ? "BID" : "RID", addr, beat,
              $sformatf("%08b", request_id), $sformatf("%08b", id),
              id === request_id);

    if (wr) begin
      skip_empty_words();
      if (write_beats.size() != beats)
        fail("SCB_W_COUNT", $sformatf("expected=%0d actual=%0d", beats, write_beats.size()));
      foreach (write_beats[i])
        if (write_beats[i].last !== (i == beats-1))
          fail("SCB_WLAST", $sformatf("beat=%0d WLAST=%b", i, write_beats[i].last));
      if (port_index >= 0 && apb_word_index != beats*words_per_beat())
        fail("SCB_APB_WRITE_INCOMPLETE",
             $sformatf("completed words=%0d expected=%0d", apb_word_index,
                       beats*words_per_beat()));
      expected_resp = port_index < 0 ? decode_resp : (write_error ? 2'b10 : 2'b00);
    end
    else begin
      check_row("SCB_RLAST", "RLAST", addr, beat,
                $sformatf("%b", read_index == beats-1), $sformatf("%b", last),
                last === (read_index == beats-1));
      expected_resp = decode_resp;
      if (port_index >= 0) begin
        first_word = read_index * words_per_beat();
        if (read_words.size() < first_word + words_per_beat()) begin
          fail("SCB_APB_READ_INCOMPLETE", $sformatf("RVALID before APB beat %0d completed", beat));
          return;
        end
        beat_error = 0;
        for (int w = 0; w < words_per_beat(); w++)
          beat_error |= (read_errors[first_word+w] === 1'b1);
        expected_resp = beat_error ? 2'b10 : 2'b00;
        if (!beat_error) begin
          for (int k = 0; k < beat_bytes; k++) begin
            lane = (addr+k) & 7;
            expected_byte = read_words[first_word+((addr[1:0]+k)/4)]
                                      [8*((addr[1:0]+k)%4) +: 8];
            actual_byte = data[8*lane +: 8];
            check_row("SCB_RDATA", "RDATA", addr, beat,
                      $sformatf("b%0d=0x%02h", lane, expected_byte),
                      $sformatf("b%0d=0x%02h", lane, actual_byte),
                      !$isunknown({expected_byte, actual_byte}) &&
                      expected_byte === actual_byte);
          end
        end
      end
    end
    check_row("SCB_RESP", wr ? "BRESP" : "RRESP", addr, beat,
              $sformatf("%02b", expected_resp), $sformatf("%02b", resp),
              resp === expected_resp);
  endfunction

  protected task monitor_axi();
    write_beat_t wb;
    bit response_present, ready;
    bit holding_b, holding_r;
    logic [9:0] current_b, held_b;
    logic [74:0] current_r, held_r;
    forever begin
      @(posedge axi_vif.common_aclk);
      if (axi_vif.master_if[0].aresetn !== 1'b1) begin
        print_transaction("RESET");
        clear_request();
        holding_b = 0;
        holding_r = 0;
        continue;
      end

      current_b = {axi_vif.master_if[0].bid[7:0], axi_vif.master_if[0].bresp[1:0]};
      current_r = {axi_vif.master_if[0].rid[7:0], axi_vif.master_if[0].rresp[1:0],
                   axi_vif.master_if[0].rlast, axi_vif.master_if[0].rdata[63:0]};
      if (holding_b && (axi_vif.master_if[0].bvalid !== 1'b1 || current_b !== held_b))
        fail("SCB_B_STALL", $sformatf("expected=%b actual=%b", held_b, current_b));
      if (holding_r && (axi_vif.master_if[0].rvalid !== 1'b1 || current_r !== held_r))
        fail("SCB_R_STALL", $sformatf("expected=%h actual=%h", held_r, current_r));
      holding_b = axi_vif.master_if[0].bvalid === 1'b1 && axi_vif.master_if[0].bready === 1'b0;
      holding_r = axi_vif.master_if[0].rvalid === 1'b1 && axi_vif.master_if[0].rready === 1'b0;
      held_b = current_b;
      held_r = current_r;

      if (axi_vif.master_if[0].bvalid === 1'b1 && (!active || !writing))
        if (!holding_b || !response_seen)
          fail("SCB_B_UNEXPECTED", "BVALID without a pending write");
      if (axi_vif.master_if[0].rvalid === 1'b1 && (!active || writing))
        fail("SCB_R_UNEXPECTED", "RVALID without a pending read");

      if (active) begin
        response_present = writing ? axi_vif.master_if[0].bvalid === 1'b1
                                   : axi_vif.master_if[0].rvalid === 1'b1;
        ready = writing ? axi_vif.master_if[0].bready === 1'b1
                        : axi_vif.master_if[0].rready === 1'b1;
        if (response_present) begin
          if (!response_seen) begin
            if (writing)
              check_response(1, current_b[9:2], current_b[1:0], 0, '0);
            else
              check_response(0, current_r[74:67], current_r[66:65],
                             current_r[64], current_r[63:0]);
          end
          response_seen = !ready;
          if (ready) begin
            if (!writing)
              read_index++;
            if (writing || read_index == beats) begin
              print_transaction("COMPLETED");
              axi_completed++;
              clear_request();
            end
          end
        end
      end

      if (axi_vif.master_if[0].awvalid === 1'b1 && axi_vif.master_if[0].awready === 1'b1)
        start_request(1, axi_vif.master_if[0].awid[7:0], axi_vif.master_if[0].awaddr[31:0],
                         axi_vif.master_if[0].awlen, axi_vif.master_if[0].awsize[2:0],
                         axi_vif.master_if[0].awburst[1:0]);
      if (axi_vif.master_if[0].arvalid === 1'b1 && axi_vif.master_if[0].arready === 1'b1)
        start_request(0, axi_vif.master_if[0].arid[7:0], axi_vif.master_if[0].araddr[31:0],
                         axi_vif.master_if[0].arlen, axi_vif.master_if[0].arsize[2:0],
                         axi_vif.master_if[0].arburst[1:0]);

      if (axi_vif.master_if[0].wvalid === 1'b1 && axi_vif.master_if[0].wready === 1'b1) begin
        if (active && !writing)
          `uvm_fatal("SCB_SCOPE", "W traffic overlaps an active read")
        wb.data = axi_vif.master_if[0].wdata[63:0];
        wb.strb = axi_vif.master_if[0].wstrb[7:0];
        wb.last = axi_vif.master_if[0].wlast;
        write_beats.push_back(wb);
      end
    end
  endtask

  protected function void check_setup(logic [31:0] sel);
    bit [31:0] addr, expected_addr, expected_sel;
    int beat;
    setup_seen = 1;
    setup_matches = 0;
    setup_sel = sel;
    setup_addr = apb_vif.paddr[31:0];
    setup_write = apb_vif.pwrite;
    setup_data = apb_vif.pwdata[31:0];
    setup_strb = apb_vif.pstrb[3:0];
    wait_cycles = 0;
    if (!active || port_index < 0) begin
      fail("SCB_APB_EXTRA", $sformatf("Unexpected APB setup PSEL=%08h PADDR=%08h",
                                      sel, setup_addr));
      return;
    end
    skip_empty_words();
    if (apb_word_index >= beats*words_per_beat()) begin
      fail("SCB_APB_EXTRA", "APB setup after all expected words");
      return;
    end
    addr = word_addr(apb_word_index);
    beat = apb_word_index / words_per_beat();
    if (decode_port(addr) != port_index)
      `uvm_fatal("SCB_SCOPE", "Burst crosses the configured APB window")
    expected_sel = 32'b1 << port_index;
    expected_addr = mask_enabled[port_index] ? addr & (window_bytes[port_index]-1) : addr;
    check_row("SCB_PSEL_MISMATCH", "PSEL", addr, beat,
              $sformatf("0x%08h", expected_sel), $sformatf("0x%08h", sel),
              sel === expected_sel);
    check_row("SCB_PADDR_MISMATCH", "PADDR", addr, beat,
              $sformatf("0x%08h", expected_addr), $sformatf("0x%08h", setup_addr),
              setup_addr === expected_addr);
    check_row("SCB_PWRITE_MISMATCH", "PWRITE", addr, beat,
              $sformatf("%b", writing), $sformatf("%b", setup_write),
              setup_write === writing);
    setup_matches = sel === expected_sel && setup_addr === expected_addr &&
                    setup_write === writing;
  endfunction

  protected function void complete_apb(int actual_port);
    bit [31:0] addr, byte_addr, first_addr;
    logic [31:0] data, expected_data;
    logic [3:0] strb;
    logic err;
    bit data_ok;
    int beat, lane;
    err = apb_vif.pslverr[actual_port];
    data = apb_vif.pwrite ? apb_vif.pwdata[31:0] : apb_vif.prdata[actual_port][31:0];
    checked_apb_count++;
    `uvm_info("SCB_APB_DONE",
      $sformatf("PS=%0d PADDR=%08h PWRITE=%b DATA=%08h PSLVERR=%b wait=%0d",
                actual_port, apb_vif.paddr[31:0], apb_vif.pwrite,
                data, err, wait_cycles), UVM_HIGH)
    if ($isunknown(err))
      fail("SCB_PSLVERR_X", $sformatf("PS=%0d PSLVERR=%b", actual_port, err));
    if (!active || port_index < 0 || apb_word_index >= beats*words_per_beat())
      return;

    addr = word_addr(apb_word_index);
    beat = apb_word_index / words_per_beat();
    lane = addr[2:0];
    if (writing) begin
      write_error |= (err === 1'b1);
      if (beat >= write_beats.size())
        fail("SCB_W_MISSING", $sformatf("APB write before W beat=%0d", beat));
      else begin
        strb = write_beats[beat].strb[lane +: 4];
        expected_data = write_beats[beat].data[8*lane +: 32];
        data_ok = !$isunknown(strb);
        for (int k = 0; k < 4; k++) begin
          if (strb[k] !== 1'b1)
            continue;
          if ($isunknown({data[8*k +: 8], expected_data[8*k +: 8]}) ||
              data[8*k +: 8] !== expected_data[8*k +: 8])
            data_ok = 0;
          if (setup_matches && err === 1'b0 && apb_vif.pstrb[k] === 1'b1)
            model_mem[addr+k] = expected_data[8*k +: 8];
        end
        check_row("SCB_PSTRB", "PSTRB", addr, beat,
                  $sformatf("%04b", strb), $sformatf("%04b", apb_vif.pstrb[3:0]),
                  !$isunknown(strb) && apb_vif.pstrb[3:0] === strb);
        check_row("SCB_WDATA", "PWDATA", addr, beat,
                  $sformatf("0x%08h", expected_data), $sformatf("0x%08h", data), data_ok);
      end
    end
    else begin
      read_words.push_back(data);
      read_errors.push_back(err);
      if (check_memory_readback && setup_matches && err === 1'b0) begin
        first_addr = beat_addr(beat);
        for (int k = 0; k < 4; k++) begin
          byte_addr = addr+k;
          if (byte_addr >= first_addr && byte_addr-first_addr < beat_bytes &&
              model_mem.exists(byte_addr)) begin
            check_row("SCB_READBACK", "READBACK", addr, beat,
                      $sformatf("b%0d=0x%02h", k, model_mem[byte_addr]),
                      $sformatf("b%0d=0x%02h", k, data[8*k +: 8]),
                      !$isunknown({data[8*k +: 8], model_mem[byte_addr]}) &&
                      data[8*k +: 8] === model_mem[byte_addr]);
          end
        end
      end
    end
    apb_word_index++;
  endfunction

  protected task monitor_apb();
    logic [31:0] sel;
    int actual_port;
    forever begin
      @(posedge apb_vif.pclk);
      if (apb_vif.presetn !== 1'b1) begin
        setup_seen = 0;
        wait_cycles = 0;
        continue;
      end
      for (int i = 0; i < PORTS; i++)
        sel[i] = apb_vif.psel[i];
      if ($isunknown(sel))
        fail("SCB_PSEL_X", $sformatf("PSEL=%032b", sel));
      if (sel === '0) begin
        if (setup_seen || apb_vif.penable === 1'b1)
          fail("SCB_APB_NO_SEL", "PSEL dropped or PENABLE asserted without PSEL");
        setup_seen = 0;
        continue;
      end
      if (apb_vif.penable === 1'b0) begin
        if (setup_seen)
          fail("SCB_APB_SETUP_REPEAT", "Setup before prior transfer completed");
        check_setup(sel);
        continue;
      end
      if (apb_vif.penable !== 1'b1 || !setup_seen) begin
        fail("SCB_APB_PHASE", "Access without a valid sampled setup");
        continue;
      end
      if (sel !== setup_sel || apb_vif.paddr[31:0] !== setup_addr ||
          apb_vif.pwrite !== setup_write ||
          (setup_write === 1'b1 && (apb_vif.pstrb[3:0] !== setup_strb ||
                                    apb_vif.pwdata[31:0] !== setup_data))) begin
        setup_matches = 0;
        fail("SCB_APB_STABILITY", "APB signals changed before transfer completed");
      end
      if ($isunknown(sel) || !$onehot(sel))
        continue;
      actual_port = 0;
      for (int i = 0; i < PORTS; i++)
        if (sel[i]) actual_port = i;
      if (apb_vif.pready[actual_port] === 1'b1) begin
        complete_apb(actual_port);
        setup_seen = 0;
        wait_cycles = 0;
      end
      else begin
        wait_cycles++;
        if ($isunknown(apb_vif.pready[actual_port]))
          fail("SCB_PREADY_X", $sformatf("PS=%0d", actual_port));
        if (wait_cycles == 1 || wait_cycles == 32)
          `uvm_info("SCB_APB_WAIT", $sformatf("PS=%0d PADDR=%08h cycles=%0d",
                    actual_port, setup_addr, wait_cycles), UVM_HIGH)
      end
    end
  endtask

  protected task drain_fifo(int port);
    svt_apb_transaction tr;
    forever begin
      apb_fifo[port].get(tr);
      if (tr == null)
        fail("SCB_APB_VIP_NULL", $sformatf("PS=%0d", port));
    end
  endtask

  virtual task run_phase(uvm_phase phase);
    foreach (apb_fifo[i]) begin
      automatic int port = i;
      fork
        drain_fifo(port);
      join_none
    end
    fork
      monitor_axi();
      monitor_apb();
    join
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    print_transaction("PENDING");
    if (active)
      fail("SCB_AXI_PENDING", $sformatf("addr=%08h id=%08b APB words=%0d",
                                       request_addr, request_id, apb_word_index));
    if (!active && write_beats.size() != 0)
      fail("SCB_W_PENDING", $sformatf("unmatched W beats=%0d", write_beats.size()));
    if (setup_seen)
      fail("SCB_APB_PENDING", $sformatf("PSEL=%08h PADDR=%08h wait=%0d",
                                       setup_sel, setup_addr, wait_cycles));
    if (axi_completed < min_axi_transactions)
      fail("SCB_TRAFFIC", $sformatf("expected_at_least=%0d completed=%0d",
                                   min_axi_transactions, axi_completed));
    `uvm_info("SCB_SUMMARY", $sformatf("AXI_bus=%0d AXI_VIP=%0d APB=%0d mismatches=%0d",
               axi_completed, vip_axi_completed, checked_apb_count, mismatch_count), UVM_LOW)
  endfunction
endclass

`endif
