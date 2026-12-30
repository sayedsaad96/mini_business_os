using System;
using System.IO;
using System.Threading.Tasks;
using Microsoft.Web.WebView2.Core;

namespace MiniBusiness.Admin
{
    internal sealed partial class AdminWindow
    {
        private async Task AttachTests(CoreWebView2 web)
        {
            ClientSize = new System.Drawing.Size(900, 640);
            await web.AddScriptToExecuteOnDocumentCreatedAsync(
                File.ReadAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "fixture.js")));
            int loads = 0;
            web.NavigationCompleted += async (s, e) => {
                try {
                    if (!e.IsSuccess) throw new Exception(e.WebErrorStatus.ToString());
                    if (++loads == 1) {
                        await SavePreview(web, "login");
                        await Check(web, "document.querySelector('header h1').textContent==='Mini Business Admin' && !$('supabaseUrl').offsetWidth && $('loginEmail').offsetWidth>0 && $('loginPassword').offsetWidth>0");
                        await Run(web, "$('loginEmail').value='operator@example.invalid';$('loginPassword').value='demo';$('loginForm').requestSubmit()");
                        await Check(web, "$('mfaCode').offsetWidth>0 && $('loginForm').offsetWidth===0");
                        await Run(web, "$('mfaCode').value='١٢٣٤٥٦';$('mfaCode').dispatchEvent(new Event('input'));$('verifyMfaBtn').click()");
                        await Check(web, "$('workspace').offsetWidth>0 && $('kpiCards').children.length===8 && !$('authSection').offsetWidth");
                        await Run(web, "document.querySelector('[data-tab=merchants]').click();$('newMerchant').open=true;$('newPreset').value='factory';$('newName').value='متجر تجريبي';$('newPhone').value='01000000000';$('createMerchantBtn').click()");
                        await Check(web, "$('detail').offsetWidth>0 && $('d_phone').value==='01000000000' && $('d_codeBranch').value==='first'");
                        await Check(web, "!!document.querySelector('[data-review=yes]')");
                        await Run(web, "document.querySelector('[data-review=yes]').click()");
                        await Check(web, "$('d_name').value==='الاسم المعتمد' && !document.querySelector('[data-review=yes]')");
                        await Run(web, "$('branchName').value='الفرع الثاني';$('createBranchBtn').click()");
                        await Check(web, "$('d_codeBranch').value==='second'");
                        await Run(web, "$('issueCodeBtn').click()");
                        await Check(web, "$('issuedCodeText').textContent==='TEST-ONLY' && $('issuedQr').naturalWidth>0");
                        await Check(web, "document.querySelectorAll('[data-cancel]').length===1");
                        await Run(web, "document.querySelector('[data-cancel]').click();$('keepCode').click();document.querySelector('[data-cancel]').click()");
                        await Check(web, "$('cancelDialog').open && $('cancelTarget').textContent.includes('ONLY')");
                        await SavePreview(web, "cancel");
                        await Run(web, "$('cancelReason').value='test';$('confirmCancel').click()");
                        await Check(web, "!document.querySelector('[data-cancel]') && $('codesBody').textContent.includes('cancelled') && $('issuedQr').hidden");
                        await Run(web, "$('d_subAction').value='reactivate';$('subTransitionBtn').click()");
                        await Check(web, "window.reopened && $('issuedQr').hidden");
                        await Run(web, "$('invoiceDue').value='2030-01-01';$('createInvoiceBtn').click()");
                        await Check(web, "$('d_invoice').options.length===2");
                        await Run(web, "$('d_invoice').value='invoice-1';$('d_amount').value='123.45';$('payBtn').click();$('payBtn').click()");
                        await Check(web, "window.payments===1 && $('paymentsBody').textContent.includes('123.45') && !$('d_amount').value");
                        await Run(web, "$('d_subAction').value='suspend';$('d_subReason').value='test';$('subTransitionBtn').click()");
                        await Check(web, "$('detailSummary').textContent.includes('suspended') && !window.fixtureErrors.length");
                        await Run(web, "$('logoutBtn').click()");
                    } else {
                        await Check(web, "!sessionStorage.length && !$('workspace').offsetWidth && $('loginForm').offsetWidth>0");
                        File.WriteAllText("result.txt", "PASS Windows WebView2: login, MFA, dashboard, merchant, branch, QR, cancellation, reactivation, payment, suspension, logout");
                        Close();
                    }
                } catch (Exception ex) { Fail(ex.Message); }
            };
        }

        private static async Task Run(CoreWebView2 web, string js)
        {
            string result = await web.ExecuteScriptAsync("(()=>{try{" + js + ";return true}catch(e){return String(e)}})()");
            if (result != "true") throw new Exception("UI action failed: " + result);
        }

        private static async Task Check(CoreWebView2 web, string js)
        {
            for (var i = 0; i < 60; i++) {
                if (await web.ExecuteScriptAsync("Boolean(" + js + ")") == "true") return;
                await Task.Delay(75);
            }
            throw new Exception("Failed: " + js + " " + await web.ExecuteScriptAsync("[document.getElementById('err').textContent,window.fixtureErrors,location.href]"));
        }

        private static async Task SavePreview(CoreWebView2 web, string name)
        {
            await Task.Delay(250);
            using (var output = File.Create(name + ".png"))
                await web.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, output);
        }
    }
}
