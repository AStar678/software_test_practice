import 'package:flutter/material.dart';

import '../../core/errors/app_error.dart';

typedef CrmSubmit = Future<void> Function(Map<String, Object?> values);

const phoneError = '请输入正确的电话号码';
const emailError = '请输入正确的邮箱地址';
final _groups = RegExp(r'^[+]?[0-9]+([ -][0-9]+)*$');
final _phone = RegExp(r'^(1[3-9][0-9]{9}|0[0-9]{9,11}|[+][1-9][0-9]{7,14})$');
const _atom = r"[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+";
const _label = r'[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?';
final _email = RegExp(
  '^$_atom([.]$_atom)*@$_label([.]$_label)+'
  r'$',
);

String? crmContactError(String field, String? raw, {Object? previous}) {
  final value = (raw ?? '').trim();
  if (value.isEmpty || value == previous?.toString().trim()) return null;
  if (field == 'phone' &&
      (value.length > 40 ||
          !_groups.hasMatch(value) ||
          !_phone.hasMatch(value.replaceAll(RegExp('[ -]'), '')))) {
    return phoneError;
  }
  if (field == 'email' && (value.length > 200 || !_email.hasMatch(value))) {
    return emailError;
  }
  return null;
}

mixin CrmFormSubmission<T extends StatefulWidget> on State<T> {
  final form = GlobalKey<FormState>();
  bool saving = false;
  String? failure;
  String? rejectedField;
  String? rejectedValue;

  String? validateContact(String key, String? value, {Object? previous}) {
    if (key == rejectedField && value?.trim() == rejectedValue) {
      return key == 'phone' ? phoneError : emailError;
    }
    return crmContactError(key, value, previous: previous);
  }

  Future<void> submit(Map<String, Object?> values, CrmSubmit? save) async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      failure = null;
    });
    try {
      if (values.isNotEmpty) await save?.call(values);
      if (mounted) Navigator.pop(context, values);
    } catch (error) {
      if (!mounted) return;
      final field = switch (error) {
        ApiException(code: 'INVALID_PHONE') => 'phone',
        ApiException(code: 'INVALID_EMAIL') => 'email',
        _ => null,
      };
      setState(() {
        saving = false;
        rejectedField = field;
        rejectedValue = values[field]?.toString();
        failure = field == null ? userMessageFor(error) : null;
      });
      form.currentState!.validate();
    }
  }
}
