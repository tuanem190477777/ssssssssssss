`ifndef X2P_APB_SLAVE_ERR_SEQ_SV
`define X2P_APB_SLAVE_ERR_SEQ_SV
class x2p_apb_slave_err_seq extends x2p_plan_seq_base;
  `uvm_object_utils(x2p_apb_slave_err_seq)
  axi_apb_scoreboard scb;
  function new(string name = "x2p_apb_slave_err_seq");
    super.new(name);
  endfunction

  // A burst can return different RRESP values on different beats.
  protected task read_error_burst(bit [31:0] target, int beats,
                                  bit [7:0] read_id, resp_t expected[]);
    fork
      begin
        fork
          begin
            `uvm_create(req)
            start_item(req);
            if (!req.randomize() with {
              xact_type == svt_axi_transaction::READ;
              addr == local::target;
              id == local::read_id;
              burst_type == svt_axi_transaction::INCR;
              burst_size == svt_axi_transaction::BURST_SIZE_64BIT;
              burst_length == local::beats;
            })
              `uvm_fatal("X2P_RAND", "Could not generate the error-injection read")
            finish_item(req);
            get_response(rsp);
            if (rsp == null)
              `uvm_fatal("X2P_RSP", "Missing AXI read response")
            if (rsp.rresp.size() != beats)
              `uvm_error("X2P_R_COUNT", $sformatf("expected=%0d actual=%0d", beats, rsp.rresp.size()))
            foreach (expected[b])
              if (b < rsp.rresp.size() && rsp.rresp[b] !== expected[b])
                `uvm_error("X2P_RRESP", $sformatf("beat=%0d expected=%s actual=%s",
                    b, expected[b].name(), rsp.rresp[b].name()))
          end
          begin
            #(response_timeout);
            `uvm_fatal("X2P_TIMEOUT", "Timed out during error-injection read")
          end
        join_any
        disable fork;
      end
    join
  endtask

  protected task error_trial(int ps, bit wr, int bytes, int beats,
                             int error_index, int waits);
    resp_t expected[];
    data_t payload[] = new[beats];
    strobe_t enables[] = new[beats];
    bit [31:0] target = port_base(ps);
    ctrl.arm_apb_error(ps, wr, bytes, beats, error_index, waits, expected);
    if (expected.size() != (wr ? 1 : beats))
      `uvm_fatal("X2P_ERROR_CFG", "Supply one BRESP or one RRESP per read beat")
    scb.expect_apb_error(target, wr, bytes, beats, error_index, waits, expected);
    if (wr) begin
      foreach (payload[b]) begin
        payload[b] = 64'hD7C6_B5A4_9382_7100 ^ ps ^ (b << 8);
        if (bytes == 4) payload[b][63:32] = 0;
        enables[b] = bytes == 8 ? 8'hff : 8'h0f;
      end
      write_words(target, bytes, INCR, 8'h71, payload, enables, expected[0]);
    end
    else if (beats == 1)
      read_words(target, bytes, INCR, 1, 8'h82, expected[0]);
    else
      read_error_burst(target, beats, 8'h82, expected);
    ctrl.verify_and_disarm_apb_error();
  endtask

  protected virtual task run_scenario();
    if (scb == null)
      `uvm_fatal("X2P_SCB", "Set seq.scb before starting T15")
    for (int ps = 0; ps < 32; ps++) begin
      for (int mask = 0; mask <= 1; mask++) begin
        ctrl.set_and_verify_slave_error_mask(bit'(mask));
        scb.set_slave_error_policy(bit'(mask));
        for (int dir = 0; dir < 2; dir++) begin
          error_trial(ps, bit'(dir), 4, 1, 0, 0);
          error_trial(ps, bit'(dir), 4, 1, 0, 3);
        end
      end
      // Propagation enabled. Inject on the first and last APB words
      // of one split beat and then of a two-beat INCR burst.
      for (int beats = 1; beats <= 2; beats++)
        for (int dir = 0; dir < 2; dir++) begin
          error_trial(ps, bit'(dir), 8, beats, 0, 0);
          error_trial(ps, bit'(dir), 8, beats, 2*beats-1, 3);
        end
      write_word(port_base(ps), 32'h15C0_0000 | ps, 8'h93);
      read_words(port_base(ps), 4, INCR, 1, 8'hA4);
    end
  endtask
endclass
`endif
